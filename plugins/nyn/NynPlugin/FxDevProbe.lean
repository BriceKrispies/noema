import NynPlugin.FxDevTables
import NynPlugin.FxGpuAgree
/-!
# `NynPlugin.FxDevProbe`: the agreement entry of the device tables (WG-6397)

A case is `[kind, byte count, packed bytes...]` (the encoding of `NynPlugin.FxGpu.agree`).  Kinds: 1
`resources.bin`, 2 `pipelines.bin`, 3 `bindgroups.bin`.  The answer is one line `<kind>:<result>`: `ok`
with the table counts and a checksum of the rows, or `err` with phase, reason and index.  The reference
side is nyn's own parsers (`plugins/nyn/harness/dev_ref.c`), which print the same lines.
-/
namespace NynPlugin.FxDev

open NynPlugin.FxGpu

def mix (h x : Nat) : Nat := (h * 1000003 + x) % 2305843009213693951

def foldBufs (bs : Array Buf) (h : Nat) : Nat → Nat
  | 0 => h
  | n + 1 =>
    let i := bs.size - (n + 1)
    let b := bs.getD i { id := 0, usage := 0, size := 0, blobOff := 0, blobLen := 0, owner := 0, flags := 0 }
    foldBufs bs (mix (mix (mix (mix (mix (mix (mix h b.id) b.usage) b.size) b.blobOff) b.blobLen) b.owner) b.flags) n

def errText (e : Err) : String :=
  String.append "err:" (String.append (Nat.repr e.phase) (String.append ":" (String.append (Nat.repr e.reason)
    (String.append ":" (Nat.repr e.index)))))

def resText (p : Parsed) : String :=
  match p.err with
  | some e => errText e
  | none =>
    String.append "ok:" (String.append (Nat.repr p.t.bufs.size) (String.append ":" (String.append
      (Nat.repr p.t.texs.size) (String.append ":" (String.append (Nat.repr p.t.smps.size) (String.append ":"
        (Nat.repr (foldBufs p.t.bufs 7 p.t.bufs.size))))))))

def pipText (p : Parsed) : String :=
  match p.err with
  | some e => errText e
  | none =>
    String.append "ok:" (String.append (Nat.repr p.t.bgls.size) (String.append ":" (String.append
      (Nat.repr p.t.layouts.size) (String.append ":" (Nat.repr p.t.pipes.size)))))

def grpText (p : Parsed) : String :=
  match p.err with
  | some e => errText e
  | none => String.append "ok:" (Nat.repr p.t.groups.size)

def probeCase (id : Nat) (b : Array Nat) : String :=
  if id = 1 then resText (parseResources b)
  else if id = 2 then pipText (parsePipelines b noTables)
  else if id = 3 then grpText (parseGroups b noTables)
  else "?"

def probeCases : List (List Nat) → String
  | [] => ""
  | c :: rest =>
    match c with
    | [] => probeCases rest
    | id :: more =>
      match more with
      | [] => probeCases rest
      | count :: packed =>
        String.append (String.append (String.append (Nat.repr id) ":")
          (probeCase id (unpackInto #[] packed count)))
          (String.append "\n" (probeCases rest))

def probe (cases : List (List Nat)) : String := probeCases cases

end NynPlugin.FxDev
