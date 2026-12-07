import Std.Data.HashMap
import Noema.Pe.Map
/-!
# Reading a program trace (`noema_tel.c`, WG-6472)

`noema-telreport TRACE [--map prog.link.map] [--exe prog.exe] [--chrome OUT.json] [--since S] [--until S]
  [--top N] [--depth D] [--min-pct P] [--bucket S] [--chrome-min-us U] [--image-base HEX]`

The trace is what `--telemetry FILE` of a Noema-built executable writes: 16-byte records, the format described at the head
of `codegen/runtime/noema_tel.c`.  This reads it and prints, per thread, a top-down tree of spans, a bottom-up table of
span self time, the time outside any span (the gaps) and the sampler's attribution of it to functions, and the counters;
`--chrome` writes the Chrome / Perfetto trace-event JSON of the spans, counters and samples.

Symbols come from the link map (`--map`, global symbols: `Noema.Pe.parseMap`) and from the executable's COFF symbol table
(`--exe`, which also names the static functions of the unit).  A sample is attributed to the function at its instruction
pointer; a sample outside the image (system or driver code) to the system call's caller, the first return address in the
image above the stack pointer.

The accounting of the program thread is: wall (first to last event) = time inside spans + time outside any span; the
outside time is named by the samples that fell in it, and `coverage` is the share of the wall that has a name (a span,
or a symbolised sample).
-/
namespace NoemaShell.TelReport
open Noema.Pe

structure Ev where
  t : UInt64
  name : UInt16
  kind : UInt8
  ring : UInt8
  arg : UInt32
  deriving Inhabited

structure Trace where
  names : Array String := Array.replicate 512 ""
  imageBase : Nat := 0
  imageSize : Nat := 0
  clocks : Array (UInt64 × UInt64) := #[]
  events : Array (Array Ev) := #[#[], #[], #[]]
  ringTid : Array Nat := #[0, 0, 0]
  ringName : Array String := #["program", "sampler", "telemetry"]
  drops : Array Nat := #[0, 0, 0]
  stopped : Bool := false
  records : Nat := 0
  file : String := ""

def u16 (b : ByteArray) (i : Nat) : UInt16 := b[i]!.toUInt16 ||| (b[i + 1]!.toUInt16 <<< 8)
def u32 (b : ByteArray) (i : Nat) : UInt32 := (u16 b i).toUInt32 ||| ((u16 b (i + 2)).toUInt32 <<< 16)
def u64 (b : ByteArray) (i : Nat) : UInt64 := (u32 b i).toUInt64 ||| ((u32 b (i + 4)).toUInt64 <<< 32)

def kBegin : UInt8 := 1
def kEnd : UInt8 := 2
def kCount : UInt8 := 3
def kSample : UInt8 := 4
def kFrame : UInt8 := 5
def kName : UInt8 := 6
def kRing : UInt8 := 7
def kClkA : UInt8 := 8
def kClkB : UInt8 := 9
def kDrop : UInt8 := 10
def kStop : UInt8 := 11
def kImage : UInt8 := 12
def kRead : UInt8 := 13
def kReadX : UInt8 := 14
def kPath : UInt8 := 15

/-- The trace of a file's bytes; a truncated file is read as far as it goes. -/
def parse (b : ByteArray) (file : String) : Except String Trace := Id.run do
  if b.size < 16 || (b.extract 0 8).toList != "NMATEL01".toUTF8.toList then
    return .error s!"{file}: not a telemetry trace (no NMATEL01 header)"
  let mut tr : Trace := { file }
  let mut pos := 16
  let mut clkA : UInt64 := 0
  let mut lastRing : Nat := 0
  while pos + 16 ≤ b.size do
    let t := u64 b pos
    let name := u16 b (pos + 8)
    let kind := b[pos + 10]!
    let ring := b[pos + 11]!
    let arg := u32 b (pos + 12)
    pos := pos + 16
    tr := { tr with records := tr.records + 1 }
    if kind == kName then
      let len := arg.toNat
      let n := (len + 15) / 16
      if pos + 16 * n > b.size then break
      let text := (String.fromUTF8? (b.extract pos (pos + len))).getD ""
      pos := pos + 16 * n
      if name == 0xFFFF then
        if lastRing < 3 then tr := { tr with ringName := tr.ringName.set! lastRing text }
      else if name.toNat < tr.names.size then tr := { tr with names := tr.names.set! name.toNat text }
    else if kind == kRing then
      lastRing := ring.toNat
      if lastRing < 3 then tr := { tr with ringTid := tr.ringTid.set! lastRing arg.toNat }
    else if kind == kClkA then clkA := t
    else if kind == kClkB then tr := { tr with clocks := tr.clocks.push (clkA, t) }
    else if kind == kImage then
      if name == 0 then tr := { tr with imageSize := t.toNat } else tr := { tr with imageBase := t.toNat }
    else if kind == kDrop then
      if ring.toNat < 3 then tr := { tr with drops := tr.drops.set! ring.toNat arg.toNat }
    else if kind == kStop then tr := { tr with stopped := true }
    else if ring.toNat < 3 then
      tr := { tr with events := tr.events.modify ring.toNat (·.push ⟨t, name, kind, ring, arg⟩) }
  return .ok tr

/-- TSC ticks to nanoseconds since the first clock reading (piecewise linear between the readings). -/
def mkClock (cl : Array (UInt64 × UInt64)) : UInt64 → Float :=
  if cl.size < 2 then fun t => t.toFloat
  else
    let t0 := cl[0]!.1
    let n0 := cl[0]!.2
    fun t =>
      -- the segment: the last reading not after t (clamped so that a segment exists on both sides)
      let seg := Id.run do
        let mut lo := 0
        let mut hi := cl.size - 1
        while lo + 1 < hi do
          let mid := (lo + hi) / 2
          if cl[mid]!.1 ≤ t then lo := mid else hi := mid
        return lo
      let (a, an) := cl[seg]!
      let (c, cn) := cl[seg + 1]!
      let slope := (cn - an).toFloat / (if c > a then (c - a).toFloat else 1.0)
      let _ := t0
      (an - n0).toFloat + (t.toFloat - a.toFloat) * slope

/-! ## Symbols -/

structure Syms where
  addrs : Array Nat := #[]
  names : Array String := #[]

def Syms.ofPairs (ps : Array (Nat × String)) : Syms :=
  let s := ps.qsort fun a b => a.1 < b.1
  { addrs := s.map (·.1), names := s.map (·.2) }

/-- The symbol at or before `addr` (a link-time address): its name and the offset into it. -/
def Syms.find (s : Syms) (addr : Nat) : Option (String × Nat) := Id.run do
  if s.addrs.isEmpty || addr < s.addrs[0]! then return none
  let mut lo := 0
  let mut hi := s.addrs.size
  while lo + 1 < hi do
    let mid := (lo + hi) / 2
    if s.addrs[mid]! ≤ addr then lo := mid else hi := mid
  return some (s.names[lo]!, addr - s.addrs[lo]!)

/-- The function symbols of a link map: the symbols that lie in a code input section. -/
def mapSyms (text : String) : Array (Nat × String) :=
  let lm := parseMap text
  let code := lm.secs.filter fun s => s.name.startsWith ".text" || s.name == ".nxexec" || s.name.startsWith ".nx"
  let inCode (a : Nat) : Bool := code.any fun s => s.addr ≤ a && a < s.addr + s.size
  (lm.syms.filter fun (_, a) => inCode a).toArray.map fun (n, a) => (a, n)

/-- The NUL-terminated text at `start`, at most up to `limit`. -/
def cstring (b : ByteArray) (start limit : Nat) : String := Id.run do
  let mut e := start
  while e < limit && e < b.size && b[e]! != 0 do e := e + 1
  return (String.fromUTF8? (b.extract start e)).getD ""

/-- The function symbols of a PE's COFF symbol table (a gcc-linked executable that was not stripped), and its image base. -/
def coffSyms (b : ByteArray) : Array (Nat × String) × Nat := Id.run do
  if b.size < 0x40 then return (#[], 0)
  let pe := (u32 b 0x3c).toNat
  if pe + 24 > b.size then return (#[], 0)
  let nsec := (u16 b (pe + 6)).toNat
  let symptr := (u32 b (pe + 12)).toNat
  let nsym := (u32 b (pe + 16)).toNat
  let optsz := (u16 b (pe + 20)).toNat
  let base := (u64 b (pe + 24 + 24)).toNat
  let mut secs : Array Nat := #[]
  for i in [0:nsec] do
    secs := secs.push (u32 b (pe + 24 + optsz + 40 * i + 12)).toNat
  let strtab := symptr + nsym * 18
  let mut out : Array (Nat × String) := #[]
  let mut i := 0
  while i < nsym do
    let q := symptr + i * 18
    if q + 18 > b.size then break
    let value := (u32 b (q + 8)).toNat
    let sec := (u16 b (q + 12)).toNat
    let typ := (u16 b (q + 14)).toNat
    let cls := b[q + 16]!.toNat
    let aux := b[q + 17]!.toNat
    if sec > 0 && sec ≤ nsec && (cls == 2 || cls == 3) && typ / 16 == 2 then
      let name :=
        if u32 b q == 0 then cstring b (strtab + (u32 b (q + 4)).toNat) b.size
        else cstring b q (q + 8)
      out := out.push (base + secs[sec - 1]! + value, name)
    i := i + 1 + aux
  return (out, base)

/-! ## Analysis of the program thread -/

structure Node where
  name : Nat
  parent : Nat
  total : Float := 0
  childTotal : Float := 0
  count : Nat := 0
  maxDur : Float := 0
  deriving Inhabited

structure Frame where
  node : Nat
  name : Nat
  start : Float
  child : Float := 0
  deriving Inhabited

structure Sample where
  t : Float
  ip : UInt32
  frames : Array UInt32
  deriving Inhabited

structure NameStat where
  self : Float := 0
  total : Float := 0
  count : Nat := 0
  maxDur : Float := 0
  deriving Inhabited

structure Span where
  name : Nat
  start : Float
  dur : Float
  arg : UInt32
  depth : Nat

structure Analysis where
  nodes : Array Node
  byName : Array NameStat
  spans : Array Span
  gap : Float
  inSpans : Float
  first : Float
  last : Float
  tlT : Array Float
  tlN : Array Nat
  counters : Array (Nat × Float × Float × Float × Nat) -- name, last, max, first t, n

/-- The innermost span name (+1) at time `t`, 0 outside any span. -/
def innermostAt (a : Analysis) (t : Float) : Nat := Id.run do
  if a.tlT.isEmpty || t < a.tlT[0]! then return 0
  let mut lo := 0
  let mut hi := a.tlT.size
  while lo + 1 < hi do
    let mid := (lo + hi) / 2
    if a.tlT[mid]! ≤ t then lo := mid else hi := mid
  return a.tlN[lo]!

def analyse (evs : Array Ev) (ns : UInt64 → Float) (since until_ : Float) (nnames : Nat) : Analysis := Id.run do
  let mut nodes : Array Node := #[{ name := 0, parent := 0 }]
  let mut index : Std.HashMap Nat Nat := {}
  let mut stack : Array Frame := #[]
  let mut byName : Array NameStat := Array.replicate nnames {}
  let mut spans : Array Span := #[]
  let mut gap : Float := 0
  let mut inSpans : Float := 0
  let mut gapStart : Float := -1
  let mut first : Float := -1
  let mut last : Float := 0
  let mut tlT : Array Float := #[]
  let mut tlN : Array Nat := #[]
  let mut ctr : Std.HashMap Nat (Float × Float × Float × Nat) := {}
  let mut order : Array Nat := #[]
  for e in evs do
    let t := ns e.t
    if t < since || t > until_ then continue
    let nm := e.name.toNat
    if first < 0 then first := t
    last := t
    if e.kind == kBegin then
      if stack.isEmpty && gapStart ≥ 0 then gap := gap + (t - gapStart)
      let parent := if stack.isEmpty then 0 else stack.back!.node
      let key := parent * 65536 + nm
      let (node, nodes', index') := match index[key]? with
        | some i => (i, nodes, index)
        | none => (nodes.size, nodes.push { name := nm, parent }, index.insert key nodes.size)
      nodes := nodes'
      index := index'
      stack := stack.push { node, name := nm, start := t }
      tlT := tlT.push t
      tlN := tlN.push (nm + 1)
    else if e.kind == kEnd then
      -- close frames down to the matching name (a missing end closes the spans above it at this time)
      let mut found := stack.any fun f => f.name == nm
      while found && !stack.isEmpty do
        let f := stack.back!
        stack := stack.pop
        let dur := t - f.start
        nodes := nodes.modify f.node fun n => { n with total := n.total + dur, count := n.count + 1, childTotal := n.childTotal + f.child, maxDur := if dur > n.maxDur then dur else n.maxDur }
        if f.name < nnames then
          byName := byName.modify f.name fun s => { s with self := s.self + (dur - f.child), total := s.total + dur, count := s.count + 1, maxDur := if dur > s.maxDur then dur else s.maxDur }
        if stack.isEmpty then inSpans := inSpans + dur
        else stack := stack.modify (stack.size - 1) fun p => { p with child := p.child + dur }
        spans := spans.push { name := f.name, start := f.start, dur, arg := if f.name == nm then e.arg else 0, depth := stack.size }
        if f.name == nm then found := false
      tlT := tlT.push t
      tlN := tlN.push (if stack.isEmpty then 0 else stack.back!.name + 1)
      if stack.isEmpty then gapStart := t
    else if e.kind == kCount then
      let v := e.arg.toNat.toFloat
      match ctr[nm]? with
      | some (_, mx, t0, n) => ctr := ctr.insert nm (v, if v > mx then v else mx, t0, n + 1)
      | none => ctr := ctr.insert nm (v, v, t, 1); order := order.push nm
  if stack.isEmpty && gapStart ≥ 0 then gap := gap + (last - gapStart)
  let cs := order.map fun nm => match ctr[nm]? with
    | some (v, mx, t0, n) => (nm, v, mx, t0, n)
    | none => (nm, 0, 0, 0, 0)
  return { nodes, byName, spans, gap, inSpans, first := if first < 0 then 0 else first, last, tlT, tlN, counters := cs }

/-- The samples of the sampler ring: each with the frames that follow it. -/
def samplesOf (evs : Array Ev) (ns : UInt64 → Float) (since until_ : Float) : Array Sample := Id.run do
  let mut out : Array Sample := #[]
  let mut cur : Option Sample := none
  let flush (out : Array Sample) (cur : Option Sample) : Array Sample :=
    match cur with
    | some s => out.push s
    | none => out
  for e in evs do
    if e.kind == kSample then
      out := flush out cur
      let t := ns e.t
      cur := if t < since || t > until_ then none else some { t, ip := e.arg, frames := #[] }
    else if e.kind == kFrame then
      cur := cur.map fun s => { s with frames := s.frames.push e.arg }
  return flush out cur

/-! ## Printing -/

/-- `x` with `d` decimals. -/
def fmtNum (x : Float) (d : Nat) : String :=
  let k := (10 : Nat) ^ d
  let neg := x < 0
  let n := ((if neg then -x else x) * k.toFloat).round.toUInt64.toNat
  let frac := toString (n % k)
  (if neg then "-" else "") ++ toString (n / k) ++ (if d == 0 then "" else "." ++ String.ofList (List.replicate (d - frac.length) '0') ++ frac)

def fmtMs (ns : Float) : String := fmtNum (ns / 1.0e6) 3

def pct (x total : Float) : String :=
  if total <= 0 then "-" else fmtNum (x / total * 100.0) 1 ++ "%"

def padL (n : Nat) (s : String) : String := String.ofList (List.replicate (n - s.length) ' ') ++ s
def padR (n : Nat) (s : String) : String := s ++ String.ofList (List.replicate (n - s.length) ' ')

structure Cfg where
  file : String := ""
  map : Option String := none
  exe : Option String := none
  chrome : Option String := none
  since : Float := 0
  until_ : Float := 1.0e18
  top : Nat := 25
  depth : Nat := 6
  minPct : Float := 0.5
  bucket : Float := 10.0
  chromeMinUs : Float := 20.0
  linkBase : Nat := 0x140000000

def nameOf (tr : Trace) (n : Nat) : String :=
  if n < tr.names.size && tr.names[n]! != "" then tr.names[n]! else s!"name#{n}"

/-- The text of a symbol lookup of a runtime instruction-pointer offset. -/
def symName (cfg : Cfg) (syms : Syms) (rva : UInt32) : String :=
  if rva == 0xFFFFFFFF then "(outside the image)"
  else match syms.find (cfg.linkBase + rva.toNat) with
    | some (n, _) => n
    | none => s!"rva {String.ofList (Nat.toDigits 16 rva.toNat)}"

/-- What a sample is named: its function, or for system or driver code the caller in the image. -/
def sampleName (cfg : Cfg) (syms : Syms) (s : Sample) : String :=
  if s.ip == 0xFFFFFFFF then
    match s.frames[0]? with
    | some f => "(system code) via " ++ symName cfg syms f
    | none => "(system code)"
  else symName cfg syms s.ip

/-! ## File reads (WG-6472): how much of each file is read, and how often the same bytes are read again -/

/-- The reads the program thread asked for: (file key, offset, length), in order; a READ whose READX was dropped is skipped. -/
def readsOf (evs : Array Ev) : Array (Nat × Nat × Nat) := Id.run do
  let mut out : Array (Nat × Nat × Nat) := #[]
  let mut i := 0
  while i + 1 < evs.size do
    if evs[i]!.kind == kRead && evs[i + 1]!.kind == kReadX then
      out := out.push (evs[i + 1]!.arg.toNat, evs[i + 1]!.t.toNat, evs[i]!.arg.toNat)
      i := i + 2
    else i := i + 1
  return out

/-- File key to path text, joined from the PATH chunks (eight characters each). -/
def pathsOf (evs : Array Ev) : Std.HashMap Nat String := Id.run do
  let mut chunks : Std.HashMap Nat (Array (Nat × UInt64)) := {}
  for e in evs do
    if e.kind == kPath then chunks := chunks.insert e.arg.toNat ((chunks.getD e.arg.toNat #[]).push (e.name.toNat, e.t))
  let mut out : Std.HashMap Nat String := {}
  for (k, cs) in chunks.toList do
    let sorted := cs.qsort fun x y => x.1 < y.1
    let mut text := ""
    let mut stop := false
    for (_, w) in sorted do
      for j in [0:8] do
        let c := ((w >>> (8 * j).toUInt64) &&& 0xFF).toNat
        if c == 0 then stop := true
        else if !stop then text := text.push (Char.ofNat c)
    out := out.insert k text
  return out

/-- The bytes covered by a set of ranges (offset, length): the union. -/
def unionBytes (rs : Array (Nat × Nat)) : Nat := Id.run do
  let sorted := rs.qsort fun x y => x.1 < y.1
  let mut total := 0
  let mut curEnd := 0
  let mut started := false
  for (o, l) in sorted do
    if !started then
      total := l; curEnd := o + l; started := true
    else if o + l > curEnd then
      total := total + (o + l - (if o > curEnd then o else curEnd))
      curEnd := o + l
  return total

def mib (n : Nat) : String := fmtNum (n.toFloat / 1048576.0) 1

def lastChars (n : Nat) (s : String) : String :=
  if s.length <= n then s else "..." ++ String.ofList (s.toList.drop (s.length - n + 3))

def readsSection (cfg : Cfg) (tr : Trace) : Array String := Id.run do
  let reads := readsOf tr.events[0]!
  if reads.isEmpty then return #[]
  let paths := pathsOf tr.events[0]!
  let name (k : Nat) : String := match paths[k]? with | some p => p | none => s!"(file key {k})"
  let mut out : Array String := #[]
  let total := reads.foldl (fun a r => a + r.2.2) 0
  -- sorted by (file, offset, length): the groups are scanned, nothing is copied per read
  let sorted := reads.qsort fun x y => x.1 < y.1 || (x.1 == y.1 && (x.2.1 < y.2.1 || (x.2.1 == y.2.1 && x.2.2 < y.2.2)))
  let mut rows : Array (Nat × Nat × Nat × Nat) := #[]
  let mut exact : Array ((Nat × Nat × Nat) × Nat) := #[]
  let mut i := 0
  while i < sorted.size do
    let k := sorted[i]!.1
    let mut j := i
    let mut bytes := 0
    let mut covered := 0
    let mut curEnd := 0
    let mut runStart := i
    while j < sorted.size && sorted[j]!.1 == k do
      let (_, o, l) := sorted[j]!
      bytes := bytes + l
      if j == i then
        covered := l
        curEnd := o + l
      else if o + l > curEnd then
        covered := covered + (o + l - (if o > curEnd then o else curEnd))
        curEnd := o + l
      if j + 1 == sorted.size || sorted[j + 1]! != sorted[j]! then
        exact := exact.push (sorted[j]!, j + 1 - runStart)
        runStart := j + 1
      j := j + 1
    rows := rows.push (k, j - i, bytes, covered)
    i := j
  let distinct := rows.foldl (fun a r => a + r.2.2.2) 0
  out := out.push ("-- file reads (ranged reads the program thread requested)")
  out := out.push (s!"   reads {reads.size}, mean length {fmtNum ((total / reads.size).toFloat / 1024.0) 1} KiB; total bytes read {total} ({mib total} MiB); distinct bytes read {distinct} ({mib distinct} MiB); re-read factor {if distinct == 0 then "-" else fmtNum (total.toFloat / distinct.toFloat) 2}")
  out := out.push (s!"   {padR 62 "file"} {padL 8 "reads"} {padL 12 "MiB read"} {padL 12 "MiB distinct"} {padL 8 "factor"}")
  for (k, n, t, d) in (rows.qsort fun x y => x.2.2.1 > y.2.2.1).toList.take cfg.top do
    out := out.push (s!"   {padR 62 (lastChars 62 (name k))} {padL 8 (toString n)} {padL 12 (mib t)} {padL 12 (mib d)} {padL 8 (if d == 0 then "-" else fmtNum (t.toFloat / d.toFloat) 2)}")
  let again := exact.filter fun (_, c) => c > 1
  let repeatedReads := again.foldl (fun a (_, c) => a + c) 0
  let repeatedBytes := again.foldl (fun a ((_, _, l), c) => a + l * (c - 1)) 0
  out := out.push (s!"   exact repeats: {again.size} ranges read more than once ({repeatedReads} reads); the repeats alone are {mib repeatedBytes} MiB")
  out := out.push (s!"   {padR 62 "range (file @ offset + length)"} {padL 8 "times"} {padL 12 "MiB wasted"}")
  for ((k, o, l), c) in (again.qsort fun x y => x.2 > y.2).toList.take cfg.top do
    out := out.push (s!"   {padR 62 (lastChars 40 (name k) ++ s!" @ {o} + {l}")} {padL 8 (toString c)} {padL 12 (mib (l * (c - 1)))}")
  out := out.push ("")
  return out

def report (cfg : Cfg) (tr : Trace) (syms : Syms) : IO (String × Analysis × Array Sample) := do
  let ns := mkClock tr.clocks
  let nn := 512
  let a := analyse tr.events[0]! ns (cfg.since * 1.0e9) (cfg.until_ * 1.0e9) nn
  let allSamples := samplesOf tr.events[1]! ns (cfg.since * 1.0e9) (cfg.until_ * 1.0e9)
  let wall := a.last - a.first
  -- only the samples inside the program thread's window name its time; the ones before and after are counted apart
  let samples := allSamples.filter fun s => s.t >= a.first && s.t <= a.last
  let outsideWindow := allSamples.size - samples.size
  let mut out : Array String := #[]
  out := out.push (s!"trace {tr.file}: {tr.records} records, {if tr.stopped then "complete" else "truncated (no end record)"}, image base {String.ofList (Nat.toDigits 16 tr.imageBase)} size {tr.imageSize}")
  out := out.push (s!"rings: " ++ ", ".intercalate ((List.range 3).map fun i => s!"{tr.ringName[i]!} (thread {tr.ringTid[i]!}, {tr.events[i]!.size} events, {tr.drops[i]!} dropped)"))
  out := out.push (s!"symbols: {syms.addrs.size}")
  -- the program thread's accounting
  out := out.push ("")
  out := out.push (s!"== program thread: wall {fmtMs wall} ms (window {fmtMs a.first} .. {fmtMs a.last} ms since the first clock reading)")
  out := out.push (s!"   in spans (top level)     {padL 12 (fmtMs a.inSpans)} ms  {pct a.inSpans wall}")
  out := out.push (s!"   outside every span       {padL 12 (fmtMs a.gap)} ms  {pct a.gap wall}")
  -- the samples in the gaps
  let mut gapNames : Std.HashMap String Nat := {}
  let mut gapN := 0
  let mut selfNames : Std.HashMap String Nat := {}
  let mut inclNames : Std.HashMap String Nat := {}
  let mut bySpan : Array Nat := Array.replicate (nn + 1) 0
  let mut unnamed := 0
  for s in samples do
    let nm := sampleName cfg syms s
    let inner := innermostAt a s.t
    bySpan := bySpan.modify inner (· + 1)
    selfNames := selfNames.insert nm (selfNames.getD nm 0 + 1)
    -- inclusive: the function at the instruction pointer and every plausible return address's function, once each
    let mut seen : Array String := #[nm]
    inclNames := inclNames.insert nm (inclNames.getD nm 0 + 1)
    for f in s.frames do
      let fnm := symName cfg syms f
      if !seen.contains fnm then
        seen := seen.push fnm
        inclNames := inclNames.insert fnm (inclNames.getD fnm 0 + 1)
    if inner == 0 then
      gapN := gapN + 1
      gapNames := gapNames.insert nm (gapNames.getD nm 0 + 1)
      if nm.startsWith "rva " then unnamed := unnamed + 1
  let nsamp := samples.size
  let gapNamed : Float := if gapN == 0 then 0 else a.gap * (gapN - unnamed).toFloat / gapN.toFloat
  let covered := a.inSpans + (if gapN == 0 then 0 else gapNamed)
  out := out.push (s!"   samples in the window: {nsamp} (one per {if nsamp == 0 then "-" else fmtMs (wall / nsamp.toFloat)} ms), {gapN} outside every span, {unnamed} of those with no symbol; {outsideWindow} more fell before the first or after the last event")
  out := out.push (s!"   named: spans {fmtMs a.inSpans} ms + symbolised samples in the gaps {fmtMs gapNamed} ms = {fmtMs covered} ms = {pct covered wall} of the wall")
  -- top down
  out := out.push ("")
  out := out.push (s!"-- top-down: spans by call path (total ms, share of the wall, self ms, count); shares below {fmtNum cfg.minPct 1}% and depths below {cfg.depth} are folded")
  let kids (parent : Nat) : Array Nat := Id.run do
    let mut ks : Array Nat := #[]
    for i in [1:a.nodes.size] do
      if a.nodes[i]!.parent == parent && !(parent == 0 && i == 0) then ks := ks.push i
    return ks.qsort fun x y => a.nodes[x]!.total > a.nodes[y]!.total
  let rec walk (fuel : Nat) (parent : Nat) (depth : Nat) (acc : Array String) : Array String :=
    match fuel with
    | 0 => acc
    | fuel + 1 => Id.run do
      let ks := (kids parent)
      let mut acc := acc
      for k in ks do
        let n := a.nodes[k]!
        if n.total / (if wall > 0 then wall else 1) * 100.0 >= cfg.minPct && depth < cfg.depth then
          let self := n.total - n.childTotal
          acc := acc.push s!"{padR (2 * depth) ""}{padR (36 - 2 * depth) (nameOf tr n.name)} {padL 12 (fmtMs n.total)} ms {padL 6 (pct n.total wall)}  self {padL 11 (fmtMs self)} ms  x{n.count}"
          acc := walk fuel k (depth + 1) acc
      return acc
  for l in walk 12 0 0 #[] do out := out.push l
  out := out.push (s!"{padR 36 "(outside every span)"} {padL 12 (fmtMs a.gap)} ms {padL 6 (pct a.gap wall)}")
  -- the gap's samples
  let gapSorted := gapNames.toArray.qsort fun x y => x.2 > y.2
  for (nm, c) in gapSorted.toList.take cfg.top do
    let est := if gapN == 0 then 0 else a.gap * c.toFloat / gapN.toFloat
    out := out.push (s!"  {padR 70 nm} {padL 8 (toString c)} samples  ~{padL 11 (fmtMs est)} ms {padL 6 (pct est wall)}")
  -- bottom up
  out := out.push ("")
  out := out.push (s!"-- bottom-up: span names by self time (ms, share of the wall, calls, mean us, longest ms); self = total minus its child spans")
  let names := (Array.range nn).filter fun i => a.byName[i]!.count > 0
  let sorted := names.qsort fun x y => a.byName[x]!.self > a.byName[y]!.self
  for i in sorted.toList.take cfg.top do
    let s := a.byName[i]!
    out := out.push (s!"{padR 36 (nameOf tr i)} {padL 12 (fmtMs s.self)} ms {padL 6 (pct s.self wall)}  x{padL 9 (toString s.count)}  mean {padL 9 (fmtNum (s.total / s.count.toFloat / 1000.0) 1)} us  max {padL 10 (fmtMs s.maxDur)} ms  (inclusive {fmtMs s.total} ms)")
  -- samples
  out := out.push ("")
  out := out.push (s!"-- samples by function, self (instruction pointer; system code by its caller): {nsamp} samples")
  let ss := selfNames.toArray.qsort fun x y => x.2 > y.2
  for (nm, c) in ss.toList.take cfg.top do
    out := out.push (s!"  {padR 70 nm} {padL 8 (toString c)} {padL 6 (pct c.toFloat nsamp.toFloat)}")
  out := out.push ("")
  out := out.push (s!"-- samples by function, inclusive (the function at the instruction pointer or among the return addresses found on the stack: a heuristic)")
  let is := inclNames.toArray.qsort fun x y => x.2 > y.2
  for (nm, c) in is.toList.take cfg.top do
    out := out.push (s!"  {padR 70 nm} {padL 8 (toString c)} {padL 6 (pct c.toFloat nsamp.toFloat)}")
  out := out.push ("")
  out := out.push (s!"-- samples by innermost span (where the sampler found the program thread)")
  let spanRows := (Array.range (nn + 1)).filter (fun i => bySpan[i]! > 0)
  let spanSorted := spanRows.qsort fun x y => bySpan[x]! > bySpan[y]!
  for i in spanSorted.toList.take cfg.top do
    out := out.push (s!"  {padR 40 (if i == 0 then "(outside every span)" else nameOf tr (i - 1))} {padL 8 (toString bySpan[i]!)} {padL 6 (pct bySpan[i]!.toFloat nsamp.toFloat)}")
  -- timeline
  out := out.push ("")
  out := out.push (s!"-- timeline: per {fmtNum cfg.bucket 0} s of the program thread, the time in spans and outside them (gaps), and the busiest top-level span")
  let nb := if wall <= 0 then 0 else ((wall / (cfg.bucket * 1.0e9)).ceil).toUInt64.toNat
  let mut inB : Array Float := Array.replicate nb 0
  let mut topB : Array (Std.HashMap Nat Float) := Array.replicate nb {}
  let bw := cfg.bucket * 1.0e9
  for sp in a.spans do
    if sp.depth == 0 then
      let mut t0 := sp.start - a.first
      let t1 := t0 + sp.dur
      while t0 < t1 do
        let b := (t0 / bw).toUInt64.toNat
        if b >= nb then break
        let edge := (b + 1).toFloat * bw
        let part := (if t1 < edge then t1 else edge) - t0
        inB := inB.modify b (· + part)
        topB := topB.modify b fun m => m.insert sp.name (m.getD sp.name 0 + part)
        t0 := t0 + part
  for b in [0:nb] do
    let w := if b + 1 == nb then wall - b.toFloat * cfg.bucket * 1.0e9 else cfg.bucket * 1.0e9
    let best := topB[b]!.toArray.qsort fun x y => x.2 > y.2
    let top := match best[0]? with | some (nm, d) => s!"{nameOf tr nm} {fmtMs d} ms" | none => "-"
    out := out.push (s!"  {padL 5 (fmtNum (b.toFloat * cfg.bucket) 0)} s: spans {padL 10 (fmtMs inB[b]!)} ms  gaps {padL 10 (fmtMs (w - inB[b]!))} ms  {padL 6 (pct (w - inB[b]!) w)} outside   top: {top}")
  -- counters
  out := out.push ("")
  out := out.push (s!"-- counters (last value, maximum, updates)")
  for (nm, v, mx, _, n) in a.counters do
    out := out.push (s!"  {padR 28 (nameOf tr nm)} last {padL 14 (toString v.toUInt64)} max {padL 14 (toString mx.toUInt64)} x{n}")
  out := out.push ("")
  out := out ++ readsSection cfg tr
  -- the sampler's stall: the last cumulative reading it wrote (ticks / 4096), converted by the trace's clock
  let stallV := (tr.events[1]!.filter fun e => e.kind == kCount).back?.map (·.arg.toNat) |>.getD 0
  let t0 : UInt64 := if tr.clocks.isEmpty then 0 else tr.clocks[0]!.1
  let stallNs := ns (t0 + (stallV * 4096).toUInt64) - ns t0
  out := out.push (s!"-- the telemetry's own cost: the sampler held the program thread suspended for at most {fmtMs stallNs} ms ({pct stallNs wall} of the wall) over {nsamp} samples (mean {if nsamp == 0 then "-" else fmtNum (stallNs / nsamp.toFloat / 1000.0) 1} us each); drops: program {tr.drops[0]!}, sampler {tr.drops[1]!}, telemetry {tr.drops[2]!}; {tr.events[0]!.size} span and counter records on the program thread")
  return ("\n".intercalate out.toList, a, samples)

/-! ## Chrome / Perfetto trace-event JSON -/

def jstr (s : String) : String :=
  "\"" ++ (s.replace "\\" "\\\\").replace "\"" "\\\"" ++ "\""

def us (ns : Float) : String := toString ((ns / 1000.0 * 1000.0).round / 1000.0)

def chrome (cfg : Cfg) (tr : Trace) (syms : Syms) (a : Analysis) (samples : Array Sample) (path : String) : IO Unit := do
  let h ← IO.FS.Handle.mk path .write
  h.putStr "{\"displayTimeUnit\":\"ms\",\"traceEvents\":[\n"
  let mut first := true
  let emit (h : IO.FS.Handle) (first : Bool) (s : String) : IO Bool := do
    h.putStr ((if first then "" else ",\n") ++ s)
    return false
  for r in [0:3] do
    first ← emit h first s!"\{\"ph\":\"M\",\"name\":\"thread_name\",\"pid\":1,\"tid\":{r + 1},\"args\":\{\"name\":{jstr (tr.ringName[r]! ++ " thread")}}}"
  let minNs := cfg.chromeMinUs * 1000.0
  for sp in a.spans do
    if sp.dur >= minNs then
      first ← emit h first s!"\{\"ph\":\"X\",\"name\":{jstr (nameOf tr sp.name)},\"pid\":1,\"tid\":1,\"ts\":{us sp.start},\"dur\":{us sp.dur},\"args\":\{\"arg\":{sp.arg}}}"
  -- counters of the program thread
  let ns := mkClock tr.clocks
  for e in tr.events[0]! do
    if e.kind == kCount then
      first ← emit h first s!"\{\"ph\":\"C\",\"name\":{jstr (nameOf tr e.name.toNat)},\"pid\":1,\"tid\":1,\"ts\":{us (ns e.t)},\"args\":\{\"value\":{e.arg}}}"
  let period := if samples.size < 2 then 1.0e6 else (samples.back!.t - samples[0]!.t) / samples.size.toFloat
  for s in samples do
    first ← emit h first s!"\{\"ph\":\"X\",\"name\":{jstr (sampleName cfg syms s)},\"pid\":1,\"tid\":2,\"ts\":{us s.t},\"dur\":{us period}}"
  h.putStr "\n]}\n"
  h.flush

def parseArgs : List String → Cfg → Cfg
  | "--map" :: v :: r, c => parseArgs r { c with map := some v }
  | "--exe" :: v :: r, c => parseArgs r { c with exe := some v }
  | "--chrome" :: v :: r, c => parseArgs r { c with chrome := some v }
  | "--since" :: v :: r, c => parseArgs r { c with since := (v.toNat?.getD 0).toFloat }
  | "--until" :: v :: r, c => parseArgs r { c with until_ := (v.toNat?.getD 0).toFloat }
  | "--top" :: v :: r, c => parseArgs r { c with top := v.toNat?.getD c.top }
  | "--depth" :: v :: r, c => parseArgs r { c with depth := v.toNat?.getD c.depth }
  | "--min-pct" :: v :: r, c => parseArgs r { c with minPct := (v.toNat?.getD 0).toFloat }
  | "--bucket" :: v :: r, c => parseArgs r { c with bucket := (v.toNat?.getD 10).toFloat }
  | "--chrome-min-us" :: v :: r, c => parseArgs r { c with chromeMinUs := (v.toNat?.getD 20).toFloat }
  | "--image-base" :: v :: r, c => parseArgs r { c with linkBase := (hexOf? v).getD c.linkBase }
  | f :: r, c => parseArgs r (if f.startsWith "--" then c else { c with file := f })
  | [], c => c

/-- Reads the trace and symbol files, prints the report, writes the Chrome JSON when asked; returns the report text. -/
def run (cfg : Cfg) : IO (Except String String) := do
  let bytes ← IO.FS.readBinFile cfg.file
  match parse bytes cfg.file with
  | .error e => return .error e
  | .ok tr =>
    let mut ps : Array (Nat × String) := #[]
    let mut cfg := cfg
    if let some e := cfg.exe then
      let (cs, base) ← do
        let b ← IO.FS.readBinFile e
        pure (coffSyms b)
      ps := ps ++ cs
      if base != 0 then cfg := { cfg with linkBase := base }
    if let some m := cfg.map then
      ps := ps ++ mapSyms (← IO.FS.readFile m)
    let syms := Syms.ofPairs ps
    let (text, a, samples) ← report cfg tr syms
    if let some c := cfg.chrome then chrome cfg tr syms a samples c
    return .ok text

end NoemaShell.TelReport
