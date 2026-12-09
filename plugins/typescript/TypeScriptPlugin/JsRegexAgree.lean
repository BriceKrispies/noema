import TypeScriptPlugin.JsRegex
import TypeScriptPlugin.JsAgree
import TypeScriptPlugin.JsTranslate
/-!
# Agreement of the RegExp engine with Node 24.15.0 (WG-6621)

A recorded regular-expression case is one line of `plugins/typescript/agreement/regex.cases.tsv`:

    id TAB pattern TAB flags TAB op TAB input TAB arg

* `pattern`, `input` and `arg` are UTF-16 code units, four lowercase hex digits per unit (no separators). `pattern` is the
  source text of the literal (between the slashes); `flags` are the literal's flags, letters from `gmsy`.
* `op` is one of `test`, `search`, `replace-tpl`, `replace-fn`, `split`, `match`:
  * `test`: `RegExp.prototype.test` on a fresh literal;
  * `search`: `String.prototype.search`;
  * `replace-tpl`: `String.prototype.replace` with the replacement string `arg` (the `$` patterns apply);
  * `replace-fn`: `String.prototype.replace` with the identity function `m => m` (`arg` is empty);
  * `split`: `String.prototype.split` with the regular expression (no limit);
  * `match`: `String.prototype.match` with the `g` flag (`arg` is empty).

The expectations are `plugins/typescript/agreement/regex.node.tsv`, lines `id TAB output`, written by
`node driver.mjs regex regex.cases.tsv` in the output form of `JsAgree` (`bool:0|1`, `num:<16 hex>`, `str:<hex>`,
`arr:[...]`, `null`).

The coordinator runs the reference side with
`noema-ts js-regex agreement/regex.cases.tsv agreement/regex.node.tsv regex`.
The mutation fixture is the same run with prefix `mut`: that engine exchanges the greedy and lazy quantifiers, so its
run must disagree on the lazy cases.

A case whose pattern is refused by name (`js.refused.regexp-*`) is reported as `REFUSED id name`, not as a
disagreement.
-/
namespace TypeScriptPlugin.JsRegexAgree

open Noema Noema.Regex TypeScriptPlugin.JsLib TypeScriptPlugin.JsRegex TypeScriptPlugin.JsAgree TypeScriptPlugin.JsTranslate

/-- The value of a node of the shared form, as the engine's `regex.Node` constructors take it (see `Node.encode`). -/
def nodeValue : Node → Value
  | .empty => .con nodeId 0 []
  | .char u => .con nodeId 1 [.lit (.int u)]
  | .any d => .con nodeId 2 [.lit (.bool d)]
  | .set neg items => .con nodeId 3 [.lit (.bool neg), .arr (items.map itemValue).toArray]
  | .seq xs => .con nodeId 4 [.arr (xs.attach.map fun ⟨x, _⟩ => nodeValue x).toArray]
  | .alt xs => .con nodeId 5 [.arr (xs.attach.map fun ⟨x, _⟩ => nodeValue x).toArray]
  | .group i n => .con nodeId 6 [.lit (.int i), nodeValue n]
  | .rep lazy mn mx gs n =>
    let maxI : Int := match mx with
      | some m => (m : Int)
      | none => -1
    let groupVs : List Value := gs.map (fun (g : Nat) => Value.lit (Lit.int (g : Int)))
    .con nodeId 7 [.lit (.bool lazy), .lit (.int (mn : Int)), .lit (.int maxI), .arr groupVs.toArray, nodeValue n]
  | .bol m => .con nodeId 8 [.lit (.bool m)]
  | .eol m => .con nodeId 9 [.lit (.bool m)]
  | .wordb neg => .con nodeId 10 [.lit (.bool neg)]
  | .look neg n => .con nodeId 11 [.lit (.bool neg), nodeValue n]
  | .backref i => .con nodeId 12 [.lit (.int i)]
where
  itemValue : Item → Value
    | .range lo hi => .con itemId 0 [.lit (.int lo), .lit (.int hi)]
    | .cls k neg => .con itemId 1 [.lit (.int k.code), .lit (.bool neg)]

/-- A string value of UTF-16 code units. -/
def strValue (us : Array UInt16) : Value := .lit (.bytes (JsNum.unitsLE us))

/-- A replacement part as its kernel value. -/
def partValue : TPart → Value
  | .lit us => .con tplId 0 [.lit (.bytes (JsNum.unitsLE (us.map fun u => UInt16.ofNat u).toArray))]
  | .whole => .con tplId 1 []
  | .pre => .con tplId 2 []
  | .post => .con tplId 3 []
  | .grp n => .con tplId 4 [.lit (.int n)]

/-- The pattern's regular-expression literal units: `/pattern/flags`. -/
def literalUnits (pat : Array UInt16) (flags : String) : List Nat :=
  [47] ++ pat.toList.map (·.toNat) ++ [47] ++ flags.toList.map (·.toNat)

/-- One case, run on the engine under the prefix (`regex` or `mut`): its id and output, or a refusal. -/
def runLine (pfx : String) (line : String) : Except (String × String) (String × String) := do
  let fields := line.splitOn "\t"
  match fields with
  | [id, pat, flags, op, input, arg] =>
    let some patU := parseUnits pat | throw (id, "unparsed-pattern")
    let some inU := parseUnits input | throw (id, "unparsed-input")
    let some argU := parseUnits arg | throw (id, "unparsed-arg")
    let p ← match parseLiteral (literalUnits patU flags) with
      | .ok r => pure r
      | .error e => throw (id, e)
    let node := nodeValue p.node
    let s := strValue inU
    let bl (b : Bool) : Value := .lit (.bool b)
    let key := "lib:" ++ pfx ++ "."
    let args : Option (String × List Value) :=
      match op with
      | "test" => some ("test", [node, s, bl p.sticky])
      | "search" => some ("search", [node, s, bl p.sticky])
      | "split" => some ("split", [node, s])
      | "match" => some ("matchAll", [node, s, bl p.sticky])
      | "replace-fn" => some ("replaceFn", [node, s, bl p.global, bl p.sticky])
      | "replace-tpl" => none
      | _ => none
    match args with
    | some (name, vs) => return (id, runCall (program []) (key ++ name) vs [])
    | none =>
      if op == "replace-tpl" then
        let parts ← match parseTemplate (argU.toList.map (·.toNat)) p.groups p.named with
          | .ok ps => pure ps
          | .error e => throw (id, e)
        let partsV := Value.arr (parts.map partValue).toArray
        return (id, runCall (program []) (key ++ "replaceTpl") [node, s, bl p.global, bl p.sticky, partsV] [])
      else throw (id, "unknown-op")
  | _ => throw ("?", "malformed-line")

/-- Runs every case line against the expectations: the agreement count, the disagreements and the refusals. -/
def regexAgreeAll (pfx : String) (lines : List String) (expected : Std.HashMap String String) :
    Nat × List String × List String :=
  lines.foldl (fun (acc : Nat × List String × List String) (line : String) =>
    match runLine pfx line with
    | .error (id, why) => (acc.1, acc.2.1, acc.2.2 ++ [s!"REFUSED {id} {why}"])
    | .ok (id, actual) =>
      match expected.get? id with
      | none => (acc.1, acc.2.1 ++ [s!"MISSING {id} actual={actual}"], acc.2.2)
      | some want =>
        if want == actual then (acc.1 + 1, acc.2.1, acc.2.2)
        else (acc.1, acc.2.1 ++ [s!"DISAGREE {id} expected={want} actual={actual}"], acc.2.2))
    (0, [], [])

end TypeScriptPlugin.JsRegexAgree
