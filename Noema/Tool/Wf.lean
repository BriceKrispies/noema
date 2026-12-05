import Noema.Graph.Object
import Noema.Authority.Path
/-!
# Tool declarations: well-formedness

What `Check` demands of a `tool` object (`ToolDecl.wf`); kept free of heavier imports so the
checker can use it.
-/
namespace Noema.Tool

open Noema Noema.Authority

/-! ## Declaration well-formedness -/

def isHex64 (s : String) : Bool :=
  decide (s.length = 64) && s.toList.all fun c => c.isDigit || decide ('a' ≤ c ∧ c ≤ 'f')

def scopeOk (s : String) : Bool := match parsePath s with | .ok _ => true | .error _ => false

def pieceHole : ArgPiece → Bool
  | .lit _ => false
  | _ => true

/-- Number of holes of a declaration: the number of values a caller supplies. -/
def holeCount (d : ToolDecl) : Nat :=
  (d.args.map fun a => (a.filter pieceHole).length).sum

def pieceWf (d : ToolDecl) : ArgPiece → Bool
  | .lit s => !s.toList.any (· == '\x00')
  | .inPath => !d.inputs.isEmpty
  | .outPath => !d.outputs.isEmpty
  | .str _ n => decide (0 < n ∧ n ≤ 4096)

/-- What `Check` demands of a tool declaration; the result names the first problem. -/
def ToolDecl.wf (d : ToolDecl) : Except String Unit :=
  if d.name.isEmpty then .error "empty tool name"
  else if !isHex64 d.sha256 then .error "sha256 must be 64 lowercase hex digits"
  else if d.paths.isEmpty then .error "no candidate binary path"
  else if !d.args.all (·.all (pieceWf d)) then .error "ill-formed argument piece (empty scope or bad length)"
  else if !d.inputs.all scopeOk then .error "an input scope is not a relative path"
  else if !d.outputs.all scopeOk then .error "an output scope is not a relative path"
  else if !d.env.all (fun (k, _) => !k.isEmpty && !k.toList.any (fun c => c == '=' || c == '\x00')) then
    .error "environment names must be nonempty and contain no '='"
  else if !d.staged.all (fun (n, h) => scopeOk n && isHex64 h && !n.toList.any (fun c => isSep c)) then
    .error "a staged companion must be a plain file name with a 64-hex sha256"
  else if d.maxProcs = 0 || 64 < d.maxProcs then .error "maxProcs must be between 1 and 64"
  else if !d.children.all (fun (p, h) => !p.isEmpty && isHex64 h && !p.toList.any (fun c => c == '\x00') &&
      !((p.replace "\\" "/").splitOn "/").any (fun c => c == "..")) then
    .error "a pinned child needs a nonempty path (no '..') and a 64-hex sha256"
  else if d.limits.memoryMb = 0 || d.limits.cpuMs = 0 || d.limits.wallMs = 0 then .error "limits must be positive"
  else .ok ()

end Noema.Tool
