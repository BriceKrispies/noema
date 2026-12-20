import Codegen.Target
/-!
# TypeScript source target for fixed-width integer expressions (WG-7276)

One ES module of exported, pure functions. Each function returns one expression over its
parameters and integer bit patterns. The target emits source only. It runs no toolchain.

All supported integers are exactly representable as ECMAScript numbers. Each leaf and each
operation is narrowed to its declared width, so addition and subtraction have exact operands
and exact results before narrowing. Multiplication uses Math.imul for the low 32 bits, since
an ordinary number product can already have lost low bits before narrowing.
-/
namespace Codegen.TypeScript

open Codegen Codegen.Target Codegen.Text

/-- Strict module bindings, plus the runtime name needed by multiplication. -/
def reservedWords : List String :=
  ["arguments", "await", "break", "case", "catch", "class", "const", "continue", "debugger",
   "default", "delete", "do", "else", "enum", "eval", "export", "extends", "false", "finally",
   "for", "function", "if", "implements", "import", "in", "instanceof", "interface", "let",
   "new", "null", "package", "private", "protected", "public", "return", "static", "super",
   "switch", "this", "throw", "true", "try", "typeof", "var", "void", "while", "with", "yield",
   "Math"]

def supports : List (String × Support) :=
  [("ty.sint.8", .native), ("ty.sint.16", .native), ("ty.sint.32", .native),
   ("ty.uint.8", .native), ("ty.uint.16", .native), ("ty.uint.32", .native),
   ("ty.*", .refused "only signed and unsigned 8, 16 and 32 bit integers are supported"),
   ("decl.func", .native), ("st.ret", .native), ("ex.var", .native), ("ex.int", .native),
   ("ex.bin.add", .native), ("ex.bin.sub", .native), ("ex.bin.mul", .shim "Math.imul"),
   ("ex.*", .refused "expected a parameter, integer bit pattern, addition, subtraction or multiplication"),
   ("st.*", .refused "only a single value return is supported"),
   ("decl.*", .refused "only function declarations are supported"),
   ("name.invalid", .refused "expected an ASCII identifier"),
   ("name.collision", .refused "duplicate exported function or duplicate parameter"),
   ("func.link", .refused "a distinct link name requires an export alias"),
   ("func.shape", .refused "expected one entry block returning an expression, with no locals or slots"),
   ("var.unbound", .refused "the expression refers to an undeclared parameter"),
   ("integer.range", .refused "integer bit pattern exceeds the declared width"),
   ("integer.type", .refused "operand and result types must match in width and signedness")]

def spec : TargetSpec :=
  { id := "typescript", version := 1, supports := supports, reserved := reservedWords,
    tools := [], steps := [], requiredFlags := [], forbiddenFlags := [],
    agreement :=
      { reference := "lean-fixed-width-integers", corpus := "typescript-integers",
        observables := ["outcome"], projections := [], variants := [("default", [])],
        memoryBytes := 8589934592, wallMs := 240000 },
    trusted := ["ECMAScript 2015 number and bitwise semantics, including unmodified Math.imul"],
    shapes := [("ident", "verbatim ASCII identifier"), ("integer", "number narrowed at each expression")] }

private def identStart (c : Char) : Bool := c.isAlpha || c == '_' || c == '$'

private def validName (x : String) : Bool :=
  match x.toList with
  | [] => false
  | c :: cs => identStart c && cs.all (fun a => identStart a || a.isDigit)

private def body? : Func → Option Ex
  | .mk _ _ _ _ [] [] entry [.mk label [.ret e]] => if entry == label then some e else none
  | _ => none

/-- The shared scan checks the constructor and width at every expression. Also check
the expected type at each edge, including the root's return type. -/
private def exprChecks (params : List Var) (expected : Ty) : Ex → List String → List String
  | .var x, ids =>
    if x.startsWith refusedMarker then ids else
    match params.find? (fun (.mk n _) => n == x) with
    | none => Target.add ids "var.unbound"
    | some (.mk _ t) => if tyId t == tyId expected then ids else Target.add ids "integer.type"
  | .int t n, ids =>
    let ids := if tyId t == tyId expected then ids else Target.add ids "integer.type"
    if t.bits ≤ 32 && n ≥ pow2 t.bits then Target.add ids "integer.range" else ids
  | .bin _ t a b, ids =>
    let ids := if tyId t == tyId expected then ids else Target.add ids "integer.type"
    exprChecks params t b (exprChecks params t a ids)
  | _, ids => ids  -- the table refuses every other expression

private def scan (seen : List String) : List Decl → List Use
  | [] => []
  | d :: ds =>
    let u := declUse d
    match d with
    | .func f@(.mk n link ret params _ _ _ _) =>
      let names := params.map (fun (.mk x _) => x)
      let ids := if seen.contains n || names.eraseDups.length != names.length then
        Target.add u.ids "name.collision" else u.ids
      let ids := if u.names.all validName then ids else Target.add ids "name.invalid"
      let ids := u.names.foldl (fun acc x => if x.startsWith refusedMarker then
        Target.add acc ("lowering.refused." ++ x) else acc) ids
      let ids := if link.isEmpty || link == n then ids else Target.add ids "func.link"
      let ids := match body? f with
        | some e => exprChecks params ret e ids
        | none => Target.add ids "func.shape"
      { u with ids } :: scan (n :: seen) ds
    | _ => u :: scan seen ds

/-- Narrow by zero extension or sign extension. These bitwise conversions also turn
JavaScript negative zero into the single integer zero. -/
private def narrow (t : Ty) (value : Text) : Text :=
  match t with
  | .uint 32 => join [.str "(", value, .str " >>> 0)"]
  | .sint 32 => join [.str "(", value, .str " | 0)"]
  | .uint 8 | .uint 16 => join [.str "(", value, .str " & ", ofNat (pow2 t.bits - 1), .str ")"]
  | .sint 8 | .sint 16 =>
    let shift := ofNat (32 - t.bits)
    join [.str "((", value, .str " << ", shift, .str ") >> ", shift, .str ")"]
  | _ => .nil

private def expression (expected : Ty) : Ex → Text
  | .var x => narrow expected (.str x)
  | .int t n => narrow t (ofNat n)
  | .bin op t a b =>
    let x := expression t a
    let y := expression t b
    narrow t (match op with
      | .add => join [x, .str " + ", y]
      | .sub => join [x, .str " - ", y]
      | .mul => join [.str "Math.imul(", x, .str ", ", y, .str ")"]
      | _ => .nil)
  | _ => .nil

private def declaration : Decl → Text
  | .func f@(.mk n _ ret params _ _ _ _) =>
    match body? f with
    | some e =>
      let args := params.map (fun (.mk x _) => Text.str (x ++ ": number"))
      join [.str "export function ", .str n, .str "(", sepBy (.str ", ") args,
            .str "): number {\n  return ", expression ret e, .str ";\n}\n"]
    | none => .nil
  | _ => .nil

def target : Target Module :=
  { spec := spec, uses := fun (.mk ds) => scan [] ds,
    print := fun
      | .mk [] => .str "export {};\n"
      | .mk ds => sepBy (.str "\n") (ds.map declaration) }

def check (m : Module) : List Refusal := target.check m

def emit (m : Module) : Emission := target.emit m

end Codegen.TypeScript
