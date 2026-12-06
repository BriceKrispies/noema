/-!
# `NynPlugin.HostTrace`: nyn's host trace, parsed (plugin, pure)

The format is nyn's `docs/host-trace.md` (rung R3, WG-6175): `steps.bin` holds length-prefixed records (ARGS, EVENTS,
COMMANDS, END), and every payload in it is a length and a SHA-256 (the bytes are in `blobs.bin`, which this module
does not read).  This module reads only `steps.bin`: enough to know the recorded events and the recorded commands
as data, and to say what a command *is* for comparison (the same fields nyn's own `replay-host` compares).

A command (an entry of a COMMANDS batch) is compared by `family`, `kind`, `identity`, payload length, the SHA-256
of its canonical payload and its blocks (`at`, length, SHA-256).  `payload_offset` is not compared: it is where
the payload sat in that run's byte region and says nothing about the command.

All readers are total: a malformed trace is an `Except` error, never a panic.
-/
namespace NynPlugin.HostTrace

def u8At (b : ByteArray) (i : Nat) : Nat := (b[i]?.getD 0).toNat

def u32At (b : ByteArray) (i : Nat) : Nat :=
  u8At b i + 256 * u8At b (i + 1) + 65536 * u8At b (i + 2) + 16777216 * u8At b (i + 3)

def u64At (b : ByteArray) (i : Nat) : Nat := u32At b i + 4294967296 * u32At b (i + 4)

def hexDigit (n : Nat) : Char := if n < 10 then Char.ofNat (48 + n) else Char.ofNat (87 + n)

def hexAt (b : ByteArray) (i n : Nat) : String :=
  String.ofList ((List.range n).flatMap fun k => [hexDigit (u8At b (i + k) / 16), hexDigit (u8At b (i + k) % 16)])

/-- A block a payload names by address: its byte offset in the payload, its length and its SHA-256. -/
structure Blk where
  at_ : Nat
  length : Nat
  sha : String
  deriving BEq

/-- One entry of a batch. -/
structure Ent where
  family : Nat
  kind : Nat
  identity : Nat
  length : Nat
  sha : String
  blocks : List Blk
  deriving BEq

structure Batch where
  reserved : Nat
  entries : Array Ent
  deriving BEq

/-- An entry's fields as the one line the replay stream is made of. -/
def Ent.line (e : Ent) : String :=
  let bs := String.intercalate "," (e.blocks.map fun k => s!"{k.at_}:{k.length}:{k.sha}")
  s!"{e.family} {e.kind} {e.identity} {e.length} {e.sha} [{bs}]"

def blocksAt (b : ByteArray) (pos : Nat) : Nat → List Blk
  | 0 => []
  | n + 1 => ⟨u32At b pos, u64At b (pos + 8), hexAt b (pos + 16) 32⟩ :: blocksAt b (pos + 48) n

/-- The entry at `pos` and the position after it. -/
def entAt (b : ByteArray) (pos : Nat) : Ent × Nat :=
  let bc := u32At b (pos + 56)
  (⟨u32At b pos, u32At b (pos + 4), u64At b (pos + 8), u32At b (pos + 20), hexAt b (pos + 24) 32,
    blocksAt b (pos + 64) bc⟩, pos + 64 + 48 * bc)

/-- `count` entries from `pos`, accumulated in `acc`, within `stop`. -/
def entriesAt (b : ByteArray) (stop : Nat) : Nat → Nat → Array Ent → Except String (Array Ent)
  | 0, _, acc => .ok acc
  | n + 1, pos, acc =>
    if pos + 64 > stop then .error "an entry runs past its record"
    else
      let (e, nxt) := entAt b pos
      if nxt > stop then .error "an entry's blocks run past its record" else entriesAt b stop n nxt (acc.push e)

/-- A batch starting at `pos`, inside a record that ends at `stop`. -/
def batchAt (b : ByteArray) (pos stop : Nat) : Except String Batch := do
  if pos + 16 > stop then throw "a batch header runs past its record"
  let count := u32At b pos
  let reserved := u32At b (pos + 4)
  let es ← entriesAt b stop count (pos + 16) #[]
  pure ⟨reserved, es⟩

structure End where
  how : Nat
  status : Nat
  steps : Nat
  deriving BEq

/-- A trace's records, as data.  `eventSpans` are the byte ranges of the ARGS and EVENTS records (header
included), which an input projection copies. -/
structure Trace where
  args : List String
  events : Array (Nat × Batch)
  commands : Array (Nat × Batch)
  end_ : Option End
  inputSpans : Array (Nat × Nat)

def argsAt (b : ByteArray) (stop : Nat) : Nat → Nat → List String → Except String (List String)
  | 0, _, acc => .ok acc.reverse
  | n + 1, p, acc =>
    if p + 4 > stop then .error "an argument runs past its record"
    else
      let len := u32At b p
      if p + 4 + len > stop then .error "an argument runs past its record"
      else argsAt b stop n (p + 4 + len) (((String.fromUTF8? (b.extract (p + 4) (p + 4 + len))).getD "") :: acc)

/-- The records from `pos`, at most `fuel` of them (every record is at least 16 bytes). -/
def recordsAt (b : ByteArray) : Nat → Nat → Trace → Except String Trace
  | 0, pos, t => if pos == b.size then .ok t else .error "trailing bytes after the last record"
  | fuel + 1, pos, t =>
    if pos == b.size then .ok t
    else if pos + 16 > b.size then .error "a record header runs past the end of the file"
    else
      let tag := u32At b pos
      let len := u64At b (pos + 8)
      let body := pos + 16
      let stop := body + len
      if stop > b.size then .error "a record runs past the end of the file"
      else if tag == 1 then
        match argsAt b stop (u32At b body) (body + 4) [] with
        | .error e => .error e
        | .ok a => recordsAt b fuel stop { t with args := a, inputSpans := t.inputSpans.push (pos, stop) }
      else if tag == 2 then
        match batchAt b (body + 8) stop with
        | .error e => .error e
        | .ok bt => recordsAt b fuel stop { t with events := t.events.push (u64At b body, bt),
                                                    inputSpans := t.inputSpans.push (pos, stop) }
      else if tag == 3 then
        match batchAt b (body + 8) stop with
        | .error e => .error e
        | .ok bt => recordsAt b fuel stop { t with commands := t.commands.push (u64At b body, bt) }
      else if tag == 4 then
        recordsAt b fuel stop { t with end_ := some ⟨u32At b body, u32At b (body + 4), u64At b (body + 8)⟩,
                                       inputSpans := t.inputSpans.push (pos, stop) }
      else .error s!"unknown record tag {tag}"

/-- The header check and the records of `b` (the whole `steps.bin`). -/
def parse (b : ByteArray) : Except String Trace :=
  if b.size < 16 then .error "steps.bin is shorter than its header"
  else if hexAt b 0 8 != "4e594e4854524331" then .error "steps.bin is not a NYNHTRC1 trace"
  else if u32At b 8 != 1 then .error "steps.bin is not version 1"
  else recordsAt b (b.size / 16 + 1) 16 ⟨[], #[], #[], none, #[]⟩

/-- The recorded command lists as steps of command lines, in step order: the shape of the replay protocol's stream
(`NoemaShell.Replay.streamText`). -/
def commandSteps (t : Trace) : List (List String) :=
  t.commands.toList.map fun (_, bt) => bt.entries.toList.map Ent.line

def commandCount (t : Trace) : Nat := t.commands.foldl (fun n (_, bt) => n + bt.entries.size) 0

end NynPlugin.HostTrace
