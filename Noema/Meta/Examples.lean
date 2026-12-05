import Noema.Meta.Propose
import Noema.Build.Named
import Noema.Core.Check
/-!
# A metaprogram written in Noema

`meta.example.rename : meta.Expr → meta.Expr` rewrites every
`prim intAdd [x, lit (int 0)]` into `x` (an equivalence-preserving rewrite),
recursively, leaving every other construct unchanged.  It is built as a kernel
expression (via the named builder), declared as a `DefDecl`, type checked
against a snapshot containing the meta package, and run on the reference
machine on a quoted sample.  The `#guard`s below are checked at build time.

(`meta.example.renameList` is its list companion; recursion goes through `ref`.)
-/
namespace Noema
namespace Meta
namespace Examples

open N

private def E : Ty := tExpr
private def LE : Ty := tList tExpr

private def nilE : NExpr := .con "meta.List" [tExpr] 0 []
private def consE (h t : NExpr) : NExpr := .con "meta.List" [tExpr] 1 [h, t]
private def ce (k : Nat) (args : List NExpr) : NExpr := .con "meta.Expr" [] k args
private def rn (x : NExpr) : NExpr := .app (.ref "meta.example.rename" []) x
private def rl (x : NExpr) : NExpr := .app (.ref "meta.example.renameList" []) x

/-- Number of fields of each `meta.Expr` constructor, in order. -/
private def exprArity : List Nat := [1, 1, 4, 2, 2, 2, 4, 2, 2, 3, 2, 2]
private def blanks (n : Nat) : List String := List.replicate n "_"

/-- Alternatives of a case on a `meta.Expr` where every one yields `d`,
except constructor `lit` (index 1) which yields `litAlt`. -/
private def exprAltsLit (litAlt : NExpr) (d : NExpr) : List (List String × NExpr) :=
  (List.range exprArity.length).map fun k =>
    if k = 1 then (["l"], litAlt) else (blanks (exprArity.getD k 0), d)

/-- `lit l` with `l = int n`, `n = 0` ⇒ the rewritten first argument. -/
private def litCheck (d : NExpr) : NExpr :=
  .case (v "l")
    ((["n"], .ite (eq (v "n") (int 0)) (rn (v "h")) d) ::
      (litDecl.ctors.drop 1).map fun c => (blanks c.fields.length, d))

private def primAlt : NExpr :=
  .letE "d" (ce 8 [v "p", rl (v "as")])
    (.case (v "p")
      ((List.range primDecl.ctors.length).map fun k =>
        if k = 0 then
          ([], .case (v "as")
            [([], v "d"),
             (["h", "t"], .case (v "t")
               [([], v "d"),
                (["h2", "t2"], .case (v "t2")
                  [([], .case (v "h2") (exprAltsLit (litCheck (v "d")) (v "d"))),
                   (["_", "_"], v "d")])])])
        else (blanks ((primDecl.ctors.getD k default).fields.length), v "d")))

private def renameBody : NExpr :=
  lam "e" E E (.case (v "e")
    [(["i"], v "e"),
     (["l"], v "e"),
     (["d", "eff", "c", "b"], ce 2 [v "d", v "eff", v "c", rn (v "b")]),
     (["f", "a"], ce 3 [rn (v "f"), rn (v "a")]),
     (["x", "y"], ce 4 [rn (v "x"), rn (v "y")]),
     (["d", "ts"], v "e"),
     (["t", "ts", "k", "as"], ce 6 [v "t", v "ts", v "k", rl (v "as")]),
     (["s", "as"], ce 7 [rn (v "s"), rl (v "as")]),
     (["p", "as"], primAlt),
     (["c", "t", "f"], ce 9 [rn (v "c"), rn (v "t"), rn (v "f")]),
     (["o", "a"], ce 10 [v "o", rn (v "a")]),
     (["t", "m"], v "e")])

private def renameListBody : NExpr :=
  lam "l" LE LE (.case (v "l")
    [([], nilE),
     (["h", "t"], consE (rn (v "h")) (rl (v "t")))])

private def toDef (ty : Ty) (b : NExpr) : DefDecl :=
  match b.toDB [] with
  | .ok e => ⟨0, ty, e⟩
  | .error m => ⟨0, ty, .fail ty m⟩

def renameDef : DefDecl := toDef (.arrow E [] E) renameBody
def renameListDef : DefDecl := toDef (.arrow LE [] LE) renameListBody

/-- The meta package plus the example metaprogram. -/
def exampleSnapshot : Snapshot :=
  (metaSnapshot.insert "meta.example.rename" (.defn renameDef)).insert
    "meta.example.renameList" (.defn renameListDef)

/-- Apply `meta.example.rename` to the quotation of `e` on the reference
machine and unquote the result. -/
def runRename (e : Expr) : Option Expr :=
  let P := exampleSnapshot.toProgram
  match run P 1000000 (Config.start (.ref "meta.example.rename" [])) with
  | (.value f, _) =>
    match run P 1000000 (.ret (quoteExpr e) [.appFun f]) with
    | (.value r, _) => unquoteExpr r
    | _ => none
  | _ => none

/-! ## Checks (evaluated at build time) -/

#guard match Check.checkSnapshot exampleSnapshot with | .ok () => true | .error _ => false

#guard match Check.infer exampleSnapshot.toProgram [] [] renameDef.body with
  | .ok t => decide (t = .arrow tExpr [] tExpr) | .error _ => false

private def zeroAdd (x : Expr) : Expr := .prim .intAdd [x, .lit (.int 0)]

-- `(x + 0) + 0` inside a function body rewrites to `x`
#guard runRename (.fn .int [] .int (zeroAdd (zeroAdd (.var 0)))) = some (.fn .int [] .int (.var 0))
-- other shapes are untouched: `x + 1`, `x - 0`, `0 + x`
#guard runRename (.prim .intAdd [.var 0, .lit (.int 1)]) = some (.prim .intAdd [.var 0, .lit (.int 1)])
#guard runRename (.prim .intSub [.var 0, .lit (.int 0)]) = some (.prim .intSub [.var 0, .lit (.int 0)])
#guard runRename (.prim .intAdd [.lit (.int 0), .var 0]) = some (.prim .intAdd [.lit (.int 0), .var 0])
-- rewriting happens under constructors, `case`, `if` and in argument lists
#guard runRename (.ite (.lit (.bool true)) (zeroAdd (.var 1)) (.con "T" [] 0 [zeroAdd (.var 2)]))
  = some (.ite (.lit (.bool true)) (.var 1) (.con "T" [] 0 [.var 2]))

end Examples
end Meta
end Noema
