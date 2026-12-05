import Noema.Graph.Object
/-!
# Command schemas: well-formedness

What `Check` demands of a `cmdschema` object (`CmdSchemaDecl.wf`).  Kept free of heavier imports so
the checker can use it.  The gate itself is `Noema.Gate.filter` (module `Noema.Gate.Filter`).
-/
namespace Noema.Gate

open Noema

/-- Names are nonempty, at most 256 bytes, without NUL. -/
def nameOk (s : String) : Bool :=
  !s.isEmpty && decide (s.utf8ByteSize ≤ 256) && !s.toList.any (· == Char.ofNat 0)

/-- No name occurs twice. -/
def uniqueNames (l : List String) : Bool := decide l.Nodup

def CmdDecl.wf (c : CmdDecl) : Bool :=
  nameOk c.name && c.fields.all (fun f => nameOk f.name) &&
  uniqueNames (c.fields.map (·.name)) && decide (c.fields.length ≤ 64)

/-- A schema is well formed when every command and field is named, names are unique within their
scope, and a command has at most 64 fields. -/
def CmdSchemaDecl.wf (s : CmdSchemaDecl) : Except String Unit :=
  if !s.commands.all CmdDecl.wf then .error "a command or field name is empty, too long or repeated, or a command has over 64 fields"
  else if !uniqueNames (s.commands.map (·.name)) then .error "a command name is repeated"
  else .ok ()

end Noema.Gate
