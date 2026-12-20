import Noema.Ingest.IR
import Noema.Ingest.CallSemantics
import Noema.Ingest.StringCases

/-! WG-7203. Connect the ordered string cases in the linked declaration to
the original source equations for every operation name. -/
namespace ArrayRefCases
open Noema Noema.Ingest Noema.Parallel

private def rows : List (String × List String) :=
  [("get?", ["Option"]), ("ofList", ["List"]), ("toList", ["List"])]

def decl : DefDecl :=
  let l := Ty.adt "grp.List" [.str]
  ⟨0, .arrow .str [] l, .fn .str [] l (StringCases.body "grp.List" (.var 0) [] rows)⟩

private theorem source (s : String) : (rows.lookup s).getD [] = arrOpRefs s := by
  unfold arrOpRefs
  split <;> simp_all [rows, List.lookup_cons, Bool.beq_eq_decide_eq]

theorem ev_refs {p : Program} {env : List Value} {e : Expr} {s : String}
    (hd : p.def? "grp.Noema.Ingest.arrOpRefs" = some decl)
    (hs : Ev p env e (.lit (.str s))) :
    Ev p env (.app (.ref "grp.Noema.Ingest.arrOpRefs" []) e)
      (listValue "grp.List" (fun x => .lit (.str x)) (arrOpRefs s)) := by
  rw [← source]
  refine ev_app (ev_ref hd ev_fn) hs (apv_clo ?_)
  exact StringCases.ev_body (e := .var 0) (ev_var rfl) rows []

end ArrayRefCases
