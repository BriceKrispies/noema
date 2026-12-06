import Noema.Gate.Filter
import NynPlugin.HostTrace
/-!
# `NynPlugin.CommandGate`: the valley's command stream through the default-deny gate (WG-6234, WG-6256)

A nyn program is a function from events to commands; a command is an entry of the list `nyn_program_step`
returns: a family, a kind, an identity, and a payload (named by length and digest in a trace) with optional
blocks.  This module states, as a `Noema.Gate.Policy`, which commands the valley render server may emit, and
turns a recorded entry into a `Noema.Gate.Command` so that `Noema.Gate.filter` decides it.

* **Schema.** One command per (family, kind) the valley's program can issue, named `c<family>_<kind>`, with
  two integer fields: `length` (payload bytes) and `blocks` (state-heap blocks the payload names).  The
  identity is a correlation number, not authority, and is not a field.
* **Grants (the valley's grant set).** The commands below, each with `length` in `[0, 65536]` (the batch's
  byte capacity, `NYN_PROGRAM_BYTE_CAPACITY`) and `blocks` in `[0, 16]`:
  FILE (family 4) kinds 6, 7, 8; WRITE (6) kind 0; STOP (9) kind 0; OWNED (10) kind 0; DEVICE (11) kinds
  4, 5, 7, 27, 28, 36, 37, 38.  Written down from the roles of the render server (read the world and shader
  files, write its outputs, drive the device, exit), not read off a trace.  Every other family (time, input,
  window, render, network, audio, inspect, tests) and every other kind is not in the schema and is denied.
* **What the gate cannot see.** The paths a FILE command names and the bytes of a device command are in the
  payload, which the gate sees only as a length: the policy does not scope them.  A path scope would need
  the payload decoded into a `path` field.
-/
namespace NynPlugin.CommandGate

open Noema Noema.Gate

def cmdName (family kind : Nat) : String := s!"c{family}_{kind}"

/-- The (family, kind) pairs of the valley's grant set. -/
def granted : List (Nat × Nat) :=
  [(4, 6), (4, 7), (4, 8), (6, 0), (9, 0), (10, 0),
   (11, 4), (11, 5), (11, 7), (11, 27), (11, 28), (11, 36), (11, 37), (11, 38)]

def fields : List CmdField := [⟨"length", .int⟩, ⟨"blocks", .int⟩]

def schema : CmdSchemaDecl := ⟨granted.map fun (f, k) => ⟨cmdName f k, fields⟩⟩

def grantFor (f k : Nat) : Grant :=
  ⟨cmdName f k, [⟨"length", .intRange 0 65536⟩, ⟨"blocks", .intRange 0 16⟩]⟩

def valleyPolicy : Policy := ⟨schema, granted.map fun (f, k) => grantFor f k⟩

def toCommand (e : HostTrace.Ent) : Command :=
  ⟨cmdName e.family e.kind, [.int e.length, .int e.blocks.length]⟩

/-- The policy's decision on a recorded entry. -/
def decide' (p : Policy) (e : HostTrace.Ent) : Decision := filter p (toCommand e)

/-- Allowed and denied counts of a batch. -/
def tally (p : Policy) (bt : HostTrace.Batch) : Nat × Nat :=
  bt.entries.foldl (fun (a, d) e => match decide' p e with
    | .allow => (a + 1, d)
    | .deny _ => (a, d + 1)) (0, 0)

end NynPlugin.CommandGate
