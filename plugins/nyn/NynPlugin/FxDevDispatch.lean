import NynPlugin.FxDevData

/-!
The device family's first decision (WG-6397), the part of nyn's `nyn_program_device` that runs before any
per-kind handler: how many payload bytes a command kind needs, which phase a too-short payload is refused
in, and whether the command first flushes the session's pending writes.
Mirrors `nyn_dv_payload_need` and the head of `nyn_program_device` in `nyn_effect_device_stream.h`.
-/
namespace NynPlugin.FxDev

/-- Payload bytes a command kind needs; `none` for a kind the family does not know (answered UNSUPPORTED). -/
def payloadNeed (kind : Nat) : Option Nat :=
  if kind == 1 then some 8
  else if kind == 2 then some 16
  else if kind == 3 then some 8
  else if kind == 4 then some 40
  else if kind == 5 then some 24
  else if kind == 6 then some 40
  else if kind == 7 then some 8
  else if kind == 20 then some 24
  else if kind == 21 then some 32
  else if kind == 22 then some 8
  else if kind == 23 then some 8
  else if kind == 24 then some 28
  else if kind == 25 then some 16
  else if kind == 26 then some 8
  else if kind == 27 then some 40
  else if kind == 28 then some 40
  else if kind == 36 then some 16
  else if kind == 37 then some 40
  else if kind == 38 then some 64
  else if kind == 39 then some 40
  else if kind == 41 then some 16
  else if kind == 44 then some 32
  else none

/-- The phase a command whose payload is shorter than `payloadNeed` is refused in. -/
def shortPhase (kind : Nat) : Nat :=
  if kind == 1 || kind == 36 then phLoad
  else if kind == 37 then phResources
  else if kind == 38 || kind == 39 then phRun
  else if kind == 28 then phRun
  else if kind == 41 then phPipelines
  else if kind >= 24 then phPresent
  else phRun

/-- Kinds that do not flush the session's pending writes first (WRITE and WRITE_OWNED). -/
def flushesFirst (kind : Nat) : Bool := !(kind == 20 || kind == 27)

/-- The family's answer before any handler: 0 proceed, 1 UNSUPPORTED reply, 2 refuse (short payload, reason
truncated file, phase `shortPhase`). `len` is the payload length. -/
def gate (kind len : Nat) : Nat :=
  match payloadNeed kind with
  | none => 1
  | some n => if len < n then 2 else 0

end NynPlugin.FxDev

namespace NynPlugin.FxDev
/-- The device entry as arrays: `[kind, payload length]` to `[gate answer]` (a prototype of the bridge
between the C glue and the definitions). -/
def gateArr (a : Array Nat) : Array Nat := #[gate (a.getD 0 0) (a.getD 1 0)]
end NynPlugin.FxDev
