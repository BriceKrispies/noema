import Lean

/-! Compare a freshly compiled module's entire private kernel inventory with
the sorted names of the authored definitions. The caller pins and compiles
the source in isolation and supplies only its output directory on LEAN_PATH.
The input is JSON data, never Lean commands. -/
open Lean

private def identifier (s : String) : Bool :=
  (s.splitOn ".").all fun part =>
    match part.toList with
    | [] => false
    | c :: cs => c.isAlpha && cs.all (fun x => x.isAlphanum || x == '_' || x == '\'')

private def natSignature : Expr → Bool
  | .forallE _ (.const ``Nat []) (.const ``Nat []) .default => true
  | .forallE _ (.const ``Nat []) (.forallE _ (.const ``Nat []) (.const ``Nat []) .default) .default => true
  | _ => false

private def members (env : Environment) (mod : Name) (expected : Array String) : IO Bool := do
  let some idx := env.getModuleIdx? mod | return false
  let some md := env.header.moduleData[idx]? | return false
  unless !md.isModule && md.imports == #[{ module := `Init }, { module := `Init, isMeta := true }] &&
      md.constNames == md.constants.map (·.name) && md.constants.size == expected.size do
    return false
  let ctx : Core.Context := { fileName := mod.toString, fileMap := FileMap.ofString "" }
  let mut names := #[]
  let mut ranges : Array DeclarationRange := #[]
  for ci in md.constants do
    let .defnInfo d := ci | return false
    let n := d.name
    let s := n.toString
    unless identifier s && s.toName == n && !n.isInternal && !n.hasMacroScopes && !isPrivateName n &&
        env.getModuleIdxFor? n == some idx && env.toKernelEnv.find? n == some ci &&
        d.safety == .safe && d.levelParams.isEmpty && d.all == [n] && natSignature d.type &&
        (d.hints matches .regular _) && !Meta.recExt.isTagged env n && !env.contains (n ++ `_unsafe_rec) &&
        !Meta.isMatcherCore env n && !isNoncomputable env n && !isMarkedMeta env n &&
        !isProtected env n && !isExtern env n && (Compiler.getImplementedBy? env n).isNone do
      return false
    let some loc := declRangeExt.find? (level := .exported) env n <|>
        declRangeExt.find? (level := .server) env n | return false
    unless loc.range.pos.lt loc.range.endPos && ranges.all (fun r =>
        !loc.range.pos.lt r.endPos || !r.pos.lt loc.range.endPos) do return false
    ranges := ranges.push loc.range
    -- With loadExts disabled, collectAxioms walks the private kernel bodies
    -- instead of relying on a cache supplied by the imported module.
    let (axs, _) ← (collectAxioms n : CoreM (Array Name)).toIO ctx { env }
    unless axs.isEmpty do return false
    names := names.push s
  return names.qsort (· < ·) == expected

private def check (raw : String) (expected : Array String) : IO Bool := do
  unless identifier raw && raw.toName.toString == raw && !expected.isEmpty &&
      expected.all identifier && expected.toList.Pairwise (· < ·) do return false
  let some path ← IO.getEnv "LEAN_PATH" | return false
  let [root] := System.SearchPath.parse path | return false
  unless root.isAbsolute do return false
  let mod := raw.toName
  searchPathRef.set ((← getBuiltinSearchPath (← findSysroot)) ++ [root])
  unless (← findOLean mod) == modToFilePath root mod "olean" do return false
  let env ← importModules #[{ module := mod }] {} (level := .private) (loadExts := false)
  members env mod expected

def main : IO Unit := do
  let input ← IO.ofExcept (Json.parse (← (← IO.getStdin).readToEnd))
  let (mod, names) : String × Array String ← IO.ofExcept (fromJson? input)
  IO.println (toJson (← check mod names)).compress
