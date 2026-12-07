import Noema.Pe.Parse
import Noema.Pe.Map
import Noema.Pe.X86
import Std.Data.HashMap
import Std.Data.HashSet
/-!
# The default-deny check of a produced executable (WG-6428)

Layer two of WG-6425: a byte-level check of the PE file a Noema build produced, made as the last step of
the build.  It reads the executable and the linker map written in the same tool run, and refuses the
build for any of these, each with a named reason:

* `hidden-os-import`: code of a role that does not list an import references it.  Code is attributed to
  an object with the linker map (each input section of the output has its object file and address range),
  and each object to a *role* by the policy (`Policy.rules`): the executor object's code may reference the
  OS functions its allow-list names; program code, the runtime and padding reference none of the file,
  network and process APIs.  A reference is a direct call or jump to an import thunk, an indirect call
  through the import address table, any rip-relative operand naming a thunk or a table slot, or (in the
  data of program and runtime objects) a pointer to one.
* `dynamic-resolution`: `GetProcAddress`, `LoadLibrary*`, `LdrGetProcedureAddress` ... referenced by a role
  that does not list them.  `executable-memory`: `VirtualProtect`, `VirtualAlloc` and the like, likewise.
* `import-not-allowed`: the import table names a function no role's allow-list contains.
  `import-by-ordinal`, `delay-import`: imports the checker cannot attribute.
* `writable-executable-section`: a section both writable and executable.
* `syscall-instruction`: `syscall`, `sysenter` or `int 2e` at the start of an instruction in the code of a
  role that is scanned for them (every role but the executor).
* `undecodable-code`: code of a scanned role the instruction decoder does not know.
* `entry-point`: the entry point is not one of the policy's startup symbols; `tls-callback`: a TLS callback
  outside the toolchain's startup code; `map-mismatch`, `no-link-map`, `malformed-pe`.

What it does not establish: code reached by a jump into the middle of an instruction is not seen (the
instruction stream is read from the start of each input section), and the map is taken from the linker run
that wrote the executable.  The OS-level layers of WG-6425 bound what a program can do even then.

Pure: bytes and map text in, a `Verdict` out.  The shell (`NoemaShell.PeCheck`) reads the files and
records the verdict in the build's provenance.
-/
namespace Noema.Pe

structure RoleSpec where
  name : String
  /-- imports (function names) the code of this role may reference -/
  allow : List String
  /-- scanned for system-call instructions -/
  syscalls : Bool := true
  /-- pointers in the role's data are checked for references to imports -/
  scanData : Bool := true
  /-- the role's code holds constants among instructions: a byte that starts no instruction is skipped -/
  resync : Bool := false
deriving Repr

inductive Matcher where
  /-- the input section's object path contains this text -/
  | obj (s : String)
  /-- the input section's name starts with this text -/
  | sec (s : String)
deriving Repr

structure Policy where
  name : String
  roles : List RoleSpec
  /-- first match wins -/
  rules : List (Matcher × String)
  defaultRole : String
  /-- symbols whose address may be the entry point -/
  entry : List String
  /-- roles whose code may be a TLS callback -/
  tlsRoles : List String
deriving Repr

structure Violation where
  rule : String
  detail : String
  count : Nat
deriving Repr, BEq

structure Verdict where
  violations : List Violation
  /-- every import in the image table: DLL, name -/
  imports : List (String × String)
  /-- per role, the imports its code references -/
  uses : List (String × List String)
  /-- per role, the policy's allow-list -/
  allow : List (String × List String)
  /-- per role, the bytes of code attributed to it -/
  codeBytes : List (String × Nat)
  insns : Nat
  entry : String
deriving Repr

def Verdict.ok (v : Verdict) : Bool := v.violations.isEmpty

/-! ### Names of the OS functions a reason is about -/

def dynamicResolution : List String :=
  ["GetProcAddress", "GetProcAddressForCaller", "LoadLibraryA", "LoadLibraryW", "LoadLibraryExA", "LoadLibraryExW",
   "LoadPackagedLibrary", "LdrGetProcedureAddress", "LdrGetProcedureAddressEx", "LdrLoadDll", "LdrGetDllHandle"]

def executableMemory : List String :=
  ["VirtualProtect", "VirtualProtectEx", "VirtualAlloc", "VirtualAllocEx", "VirtualAllocExNuma",
   "NtProtectVirtualMemory", "NtAllocateVirtualMemory", "HeapCreate", "MapViewOfFile", "MapViewOfFileEx",
   "MapViewOfFile3", "NtMapViewOfSection", "WriteProcessMemory", "SetProcessValidCallTargets"]

def startsWithAny (n : String) (ps : List String) : Bool := ps.any fun q => n.startsWith q

/-- The kind of OS function a name is, for the reason text (a name outside every kind is `other`). -/
def kindOf (n : String) : String :=
  if dynamicResolution.contains n then "dynamic-resolution"
  else if executableMemory.contains n then "executable-memory"
  else if startsWithAny n ["WSA", "WinHttp", "Internet", "URL", "socket", "connect", "bind", "listen", "accept",
      "send", "recv", "getaddrinfo", "gethostby", "closesocket", "select", "ioctlsocket", "InetNtop", "inet_"] then "network"
  else if startsWithAny n ["CreateProcess", "ShellExecute", "WinExec", "system", "_spawn", "_wspawn", "_exec", "_wexec",
      "OpenProcess", "TerminateProcess", "CreateRemoteThread", "NtCreateUserProcess", "_popen", "_wpopen"] then "process"
  else if startsWithAny n ["CreateFile", "DeleteFile", "MoveFile", "CopyFile", "CreateDirectory", "RemoveDirectory",
      "FindFirstFile", "FindNextFile", "GetFileAttr", "SetFileAttr", "ReadFile", "WriteFile", "NtCreateFile", "NtOpenFile",
      "CreateNamedPipe", "fopen", "_wfopen", "freopen", "_open", "_wopen", "remove", "_wremove", "rename", "_wrename",
      "_findfirst", "_wfindfirst", "_stat", "_wstat", "_mkdir", "_wmkdir", "_rmdir", "_wrmdir", "_unlink", "_wunlink",
      "_sopen", "_creat", "tmpfile", "_fsopen", "_wfsopen", "GetFinalPathName", "SetCurrentDirectory", "_chdir"] then "file"
  else "other"

def reasonOf (n : String) : String :=
  match kindOf n with
  | "dynamic-resolution" => "dynamic-resolution"
  | "executable-memory" => "executable-memory"
  | _ => "hidden-os-import"

/-! ### State of a check -/

structure Acc where
  insns : Nat := 0
  viol : Std.HashMap String Violation := {}
  uses : Std.HashSet String := {}
  code : Std.HashMap String Nat := {}

def Acc.add (a : Acc) (rule key detail : String) : Acc :=
  let k := rule ++ "|" ++ key
  match a.viol[k]? with
  | some v => { a with viol := a.viol.insert k { v with count := v.count + 1 } }
  | none => { a with viol := a.viol.insert k { rule, detail, count := 1 } }

structure Region where
  addr : Nat
  size : Nat
  off : Nat
  obj : String
  sec : String
  role : String
  exec : Bool
deriving Repr

def matches? (m : Matcher) (r : InSec) : Bool :=
  match m with
  | .obj s => (r.obj.splitOn s).length > 1
  | .sec s => r.name.startsWith s

def roleOf (p : Policy) (r : InSec) : String :=
  match p.rules.find? fun (m, _) => matches? m r with
  | some (_, role) => role
  | none => p.defaultRole

def Policy.role? (p : Policy) (n : String) : Option RoleSpec := p.roles.find? (·.name == n)

def hex (n : Nat) : String :=
  let ds := Nat.toDigits 16 n
  "0x" ++ String.ofList ds

/-- The files' name only: the text after the last `/` or `\`. -/
def baseName (s : String) : String :=
  match (s.replace "\\" "/").splitOn "/" with
  | [] => s
  | xs => xs.getLast?.getD s

/-- Walk the instructions of one region from its start; `f` sees each decoded instruction.  Returns the
state and the file position of the first byte no instruction could be read at, if there was one.  With
`resync` the walk goes on one byte later after such a byte (code that holds constants, as the C library's
floating-point routines do); without it the walk ends there. -/
def sweep {σ : Type} (resync : Bool) (b : ByteArray) (lim : Nat) (f : σ → Nat → Insn → σ) (s : σ) (p : Nat)
    (first : Option Nat) : Nat → σ × Option Nat
  | 0 => (s, first.orElse fun _ => if p < lim then some p else none)
  | fuel + 1 =>
    if p < lim then
      match decode b p lim with
      | none =>
        if resync then sweep resync b lim f s (p + 1) (first.orElse fun _ => some p) fuel
        else (s, first.orElse fun _ => some p)
      | some i => sweep resync b lim f (f s p i) (p + i.len) first fuel
    else (s, first)

def targetOf (va len : Nat) (d : Int) : Option Nat :=
  let t : Int := (va : Int) + len + d
  if t < 0 then none else some t.toNat

/-- Import references of one instruction: names of imports its operands denote. -/
def refsOf (iat thunks : Std.HashMap Nat String) (va : Nat) (i : Insn) : List String :=
  let viaBranch := match i.branch with
    | some d => (targetOf va i.len d).bind (thunks[·]?)
    | none => none
  let viaRip := match i.ripDisp with
    | some d => (targetOf va i.len d).bind fun t => (iat[t]?).orElse fun _ => thunks[t]?
    | none => none
  (viaBranch.toList ++ viaRip.toList)

/-- Pass one: the import thunks (`jmp [rip + slot]` instructions that jump through a table slot). -/
def collectThunks (b : ByteArray) (iat : Std.HashMap Nat String) (regs : List Region) :
    Std.HashMap Nat String :=
  regs.foldl (fun th r =>
    if !r.exec then th
    else
      let f := fun (t : Std.HashMap Nat String) (p : Nat) (i : Insn) =>
        if i.opc == 0xFF && i.reg == 4 then
          match i.ripDisp with
          | some d =>
            let va := r.addr + (p - r.off)
            match (targetOf va i.len d).bind (iat[·]?) with
            | some n => t.insert va n
            | none => t
          | none => t
        else t
      (sweep true b (r.off + r.size) f th r.off none r.size).1) {}

/-- Input sections the linker places among code but that hold constructor and destructor tables, not code. -/
def isDataSection (n : String) : Bool := n.startsWith ".ctors" || n.startsWith ".dtors" || n == ".ldata"

def mkRegions (p : Policy) (img : Image) (lm : LinkMap) : List Region × List String :=
  lm.secs.foldl (fun (acc : List Region × List String) s =>
    if s.size = 0 || s.addr < img.imageBase then acc
    else
      let rva := s.addr - img.imageBase
      match sectionOfRva img.sections rva with
      | none => acc
      | some ps =>
        match rvaToOff img.sections rva with
        | none => if ps.executable then (acc.1, s!"{s.name} of {baseName s.obj} at {hex s.addr} has no file bytes" :: acc.2) else acc
        | some off =>
          if rva - ps.rva + s.size ≤ ps.rawSize then
            ({ addr := s.addr, size := s.size, off, obj := s.obj, sec := s.name, role := roleOf p s,
               exec := ps.executable && !isDataSection s.name } :: acc.1, acc.2)
          else (acc.1, s!"{s.name} of {baseName s.obj} at {hex s.addr} passes the end of its section's data" :: acc.2)) ([], [])

/-- Executable bytes the map does not account for (alignment between input sections), as regions of the
default role, so that nothing in an executable section goes unscanned. -/
def gapRegions (p : Policy) (img : Image) (regs : List Region) : List Region :=
  img.sections.foldl (fun acc ps =>
    if !ps.executable then acc
    else
      let lo := img.imageBase + ps.rva
      let hi := lo + min ps.vsize ps.rawSize
      let inSec := (regs.filter fun r => lo ≤ r.addr && r.addr < hi).toArray.qsort (fun x y => x.addr < y.addr)
      let (gaps, cur) := inSec.foldl (fun (g, c) r =>
        let g' := if c < r.addr then
            { addr := c, size := r.addr - c, off := ps.rawPtr + (c - lo), obj := "(gap)", sec := ps.name,
              role := p.defaultRole, exec := true } :: g
          else g
        (g', max c (r.addr + r.size))) ([], lo)
      let gaps := if cur < hi then
          { addr := cur, size := hi - cur, off := ps.rawPtr + (cur - lo), obj := "(gap)", sec := ps.name,
            role := p.defaultRole, exec := true : Region } :: gaps
        else gaps
      gaps ++ acc) []

def sortedKeys (xs : List String) : List String :=
  (xs.toArray.qsort (· < ·)).toList

def tlsCallbacks (b : ByteArray) (img : Image) : List Nat :=
  match img.dirs[9]? with
  | some (rva, _) =>
    if rva = 0 then [] else
    match rvaToOff img.sections rva with
    | none => []
    | some off =>
      match rd64 b (off + 24) with
      | some va =>
        if va < img.imageBase then [] else
        match rvaToOff img.sections (va - img.imageBase) with
        | none => []
        | some co =>
          let rec go (k : Nat) : Nat → List Nat
            | 0 => []
            | fuel + 1 =>
              match rd64 b (co + 8 * k) with
              | some 0 => []
              | some v => v :: go (k + 1) fuel
              | none => []
          go 0 256
      | none => []
  | none => []

/-- Sections both writable and executable. -/
def wxViolations (ss : List Section) : List Violation :=
  (ss.filter fun s => s.executable && s.writable).map fun s =>
    { rule := "writable-executable-section", detail := s!"section {s.name} is writable and executable", count := 1 }

theorem wxViolations_spec (ss : List Section) :
    wxViolations ss = [] ↔ ∀ s ∈ ss, ¬ (s.executable = true ∧ s.writable = true) := by
  unfold wxViolations
  rw [List.map_eq_nil_iff, List.filter_eq_nil_iff]
  constructor
  · intro h s hs hc
    have := h s hs
    simp [hc.1, hc.2] at this
  · intro h s hs
    have := h s hs
    simp only [Bool.and_eq_true] at this ⊢
    simpa using this

/-- The entry point must be the address of one of the policy's startup symbols. -/
def entryViolations (p : Policy) (lm : LinkMap) (entryVa : Nat) : List Violation :=
  if (lm.syms.filter fun (n, v) => v == entryVa && p.entry.contains n).isEmpty then
    [{ rule := "entry-point", detail := s!"the entry point {hex entryVa} is not one of {p.entry}", count := 1 }]
  else []

theorem entryViolations_spec (p : Policy) (lm : LinkMap) (va : Nat) (h : entryViolations p lm va = []) :
    ∃ n, (n, va) ∈ lm.syms ∧ n ∈ p.entry := by
  unfold entryViolations at h
  split at h
  · simp at h
  · rename_i hne
    have : (lm.syms.filter fun (n, v) => v == va && p.entry.contains n) ≠ [] := by
      intro hh; exact hne (List.isEmpty_iff.mpr hh)
    obtain ⟨⟨n, v⟩, hm⟩ := List.exists_mem_of_ne_nil _ this
    simp only [List.mem_filter, Bool.and_eq_true, beq_iff_eq] at hm
    obtain ⟨hmem, hv, hc⟩ := hm
    subst hv
    exact ⟨n, hmem, List.contains_iff_mem.mp hc⟩

def checkImage (p : Policy) (exe : ByteArray) (lm : LinkMap) (img : Image) : Verdict :=
    let base := img.imageBase
    let (regs0, mism) := mkRegions p img lm
    let regs := regs0 ++ gapRegions p img regs0
    let iat : Std.HashMap Nat String := img.imports.foldl (fun m i => m.insert (base + i.slot) i.name) {}
    let thunks := collectThunks exe iat regs
    let roleAllow (r : String) : List String := ((p.role? r).map (·.allow)).getD []
    let allAllowed : List String := p.roles.foldl (fun a r => a ++ r.allow) []
    -- whole-image rules
    let a0 : Acc := {}
    let a1 := a0
    let a2 := mism.foldl (fun a m => a.add "map-mismatch" m m) a1
    let a3 := img.imports.foldl (fun a i =>
      if i.ordinal.isSome then a.add "import-by-ordinal" (i.dll ++ toString i.ordinal) s!"{i.dll} is imported by ordinal {i.ordinal.getD 0}"
      else if allAllowed.contains i.name then a
      else a.add (if kindOf i.name == "other" then "import-not-allowed" else reasonOf i.name) i.name
        s!"import {i.dll}!{i.name} ({kindOf i.name}) is in the import table and no role's allow-list names it") a2
    let a4 := match img.dirs[13]? with
      | some (rva, sz) => if rva ≠ 0 || sz ≠ 0 then a3.add "delay-import" "delay" "the image has a delay-load import directory" else a3
      | none => a3
    -- code
    let codeRegs := regs.filter (·.exec)
    let a5 := codeRegs.foldl (fun a r =>
      let spec := p.role? r.role
      let allow := roleAllow r.role
      let scanSys := (spec.map (·.syscalls)).getD true
      let f := fun (a : Acc) (pos : Nat) (i : Insn) =>
        let va := r.addr + (pos - r.off)
        let a := { a with insns := a.insns + 1 }
        let a := if i.sys && scanSys then
            a.add "syscall-instruction" (r.role ++ baseName r.obj) s!"system-call instruction at {hex va} in {r.role} code ({baseName r.obj}, {r.sec})"
          else a
        (if thunks.contains va then [] else refsOf iat thunks va i).foldl (fun a n =>
          let a := { a with uses := a.uses.insert (r.role ++ "\u0000" ++ n) }
          if allow.contains n then a
          else a.add (reasonOf n) (r.role ++ "|" ++ baseName r.obj ++ "|" ++ n)
            s!"{r.role} code in {baseName r.obj} ({r.sec}, first at {hex va}) references {n} ({kindOf n}), which the {r.role} role does not list") a
      let (a, bad) := sweep ((spec.map (·.resync)).getD false) exe (r.off + r.size) f a r.off none r.size
      let a := match (if (spec.map (·.resync)).getD false then none else bad) with
        | some q => a.add "undecodable-code" (r.role ++ baseName r.obj) s!"undecodable instruction at {hex (r.addr + (q - r.off))} in {r.role} code ({baseName r.obj}, {r.sec})"
        | none => a
      { a with code := a.code.insert r.role (a.code.getD r.role 0 + r.size) }) a4
    -- pointers to imports in the data of the roles that are scanned for them
    let a6 := (regs.filter fun r => !r.exec).foldl (fun a r =>
      let spec := p.role? r.role
      if !((spec.map (·.scanData)).getD true) then a
      else
        let allow := roleAllow r.role
        let n8 := r.size / 8
        (List.range n8).foldl (fun a k =>
          match rd64 exe (r.off + 8 * k) with
          | some v =>
            match (iat[v]?).orElse fun _ => thunks[v]? with
            | some n =>
              if allow.contains n then a
              else a.add (reasonOf n) (r.role ++ "|data|" ++ baseName r.obj ++ "|" ++ n)
                s!"{r.role} data in {baseName r.obj} ({r.sec}) holds a pointer to {n} ({kindOf n})"
            | none => a
          | none => a) a) a5
    -- entry point
    let entryVa := base + img.entryRva
    let entryNames := (lm.syms.filter fun (n, v) => v == entryVa && p.entry.contains n).map (·.1)
    let a7 := a6
    let roleAt (va : Nat) : Option String := (codeRegs.find? fun r => r.addr ≤ va && va < r.addr + r.size).map (·.role)
    let a8 := (tlsCallbacks exe img).foldl (fun a va =>
      match roleAt va with
      | some r => if p.tlsRoles.contains r then a else a.add "tls-callback" (hex va) s!"TLS callback at {hex va} is {r} code"
      | none => a.add "tls-callback" (hex va) s!"TLS callback at {hex va} is in no attributed code") a7
    let accViols := (a8.viol.toList.map (·.2)).toArray.qsort (fun x y => x.rule ++ x.detail < y.rule ++ y.detail) |>.toList
    let viols := wxViolations img.sections ++ entryViolations p lm entryVa ++ accViols
    let uses := p.roles.map fun r =>
      (r.name, sortedKeys ((a8.uses.toList.filterMap fun k =>
        match k.splitOn "\u0000" with
        | [ro, n] => if ro == r.name then some n else none
        | _ => none)))
    { violations := viols,
      imports := img.imports.map fun i => (i.dll, if i.ordinal.isSome then s!"#{i.ordinal.getD 0}" else i.name),
      uses, allow := p.roles.map fun r => (r.name, sortedKeys r.allow),
      codeBytes := p.roles.map fun r => (r.name, a8.code.getD r.name 0),
      insns := a8.insns, entry := (entryNames.head?.getD "") }

def check (p : Policy) (exe : ByteArray) (mapText : String) : Verdict :=
  let fail (rule detail : String) : Verdict :=
    { violations := [{ rule, detail, count := 1 }], imports := [], uses := [], allow := [], codeBytes := [], insns := 0, entry := "" }
  match parse exe with
  | .error e => fail "malformed-pe" e
  | .ok img =>
    let lm := parseMap mapText
    if lm.secs.isEmpty then fail "no-link-map" "the linker map has no input sections"
    else checkImage p exe lm img

/-- The virtual address of every instruction the decoder finds in the executable's code regions (for
checking the decoder against a disassembler). -/
def instructionStarts (p : Policy) (exe : ByteArray) (mapText : String) : Array Nat :=
  match parse exe with
  | .error _ => #[]
  | .ok img =>
    let lm := parseMap mapText
    let (regs0, _) := mkRegions p img lm
    let regs := regs0 ++ gapRegions p img regs0
    regs.foldl (fun acc r =>
      if !r.exec then acc
      else (sweep true exe (r.off + r.size)
        (fun (a : Array Nat) (pos : Nat) (_ : Insn) => a.push (r.addr + (pos - r.off))) acc r.off none r.size).1) #[]

/-! ### What the verdict guarantees -/

/-- A verdict with no violation means the image parsed and no section is both writable and executable. -/
theorem check_ok_no_wx (p : Policy) (exe : ByteArray) (m : String) (h : (check p exe m).ok = true) :
    ∃ img, parse exe = .ok img ∧ ∀ s ∈ img.sections, ¬ (s.executable = true ∧ s.writable = true) := by
  unfold check at h
  cases hp : parse exe with
  | error e => rw [hp] at h; simp [Verdict.ok] at h
  | ok img =>
    rw [hp] at h
    refine ⟨img, rfl, ?_⟩
    simp only at h
    split at h
    · simp [Verdict.ok] at h
    · unfold checkImage at h
      simp only [Verdict.ok, List.isEmpty_iff, List.append_eq_nil_iff] at h
      exact (wxViolations_spec _).mp h.1.1

/-- A verdict with no violation means the entry point is the address of a startup symbol of the policy. -/
theorem check_ok_entry (p : Policy) (exe : ByteArray) (m : String) (h : (check p exe m).ok = true) :
    ∃ img n, parse exe = .ok img ∧ (n, img.imageBase + img.entryRva) ∈ (parseMap m).syms ∧ n ∈ p.entry := by
  unfold check at h
  cases hp : parse exe with
  | error e => rw [hp] at h; simp [Verdict.ok] at h
  | ok img =>
    rw [hp] at h
    simp only at h
    split at h
    · simp [Verdict.ok] at h
    · unfold checkImage at h
      simp only [Verdict.ok, List.isEmpty_iff, List.append_eq_nil_iff] at h
      obtain ⟨n, hn1, hn2⟩ := entryViolations_spec _ _ _ h.1.2
      exact ⟨img, n, rfl, hn1, hn2⟩

end Noema.Pe
