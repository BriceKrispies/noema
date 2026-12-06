import Noema
import Noema.Host.WindowPolicy
/-!
# The window policy on the reference machine (WG-6286)

Part of the routine primitive test exe (`noema-primitive-test`): each check runs a policy definition of
`Noema.Host.WindowPolicy` on the reference machine and compares its JSON outcome with the expected one.
-/
namespace WindowPolicyCheck
open Noema Noema.Compile Noema.Backend Noema.Authority Noema.Host.Window

def snapOf (ds : List (DefId × Ty × NExpr)) : Except String Snapshot := do
  let mut s := Snapshot.empty
  for (t, d) in hostTypes do s := s.insert t (.type d)
  for (op, d) in hostEffects do s := s.insert op (.effect d)
  for (n, ty, body) in ds do
    let b ← body.toDB []
    s := s.insert n (.defn ⟨0, ty, b⟩)
  return s

def callE (f : DefId) (args : List NExpr) : NExpr := args.foldl (fun acc a => .app acc a) (.ref f [])
def infoRec (xs : List Int) : NExpr := .con WindowInfoTy [] 0 (xs.map N.int)

/-- The JSON outcome of `body` (of type `ty`) run as `main ()` on the reference machine. -/
def outcomeOf (ty : Ty) (body : NExpr) : String :=
  let mainDef : DefId × Ty × NExpr := ("main", Ty.fn1 .unit ty, N.lam "u" .unit ty body)
  match snapOf (defs ++ [mainDef]) with
  | .error e => s!"construction: {e}"
  | .ok s =>
    match Check.checkSnapshot s with
    | .error _ => "ill-typed"
    | .ok _ =>
      match lower s (.app (.ref "main" []) (.lit .unit)) with
      | .error _ => "lowering failed"
      | .ok prog => (refRun prog EffectiveAuthority.none 50000000 1000 {} prog.start).1.json

def workInfo : List Int := [0, 0, 5120, 1400, 0, 0, 5120, 1440, 120, 20, 49, 0, 0, 0, 0, 0]
def restoredInfo : List Int := [0, 0, 5120, 1400, 0, 0, 5120, 1440, 120, 20, 49, 6000, 100, 7000, 900, 1]

def placeOf (info : List Int) (w h mode : Int) : String :=
  outcomeOf (.adt WindowPlaceTy []) (callE "window.place" [N.int 5, infoRec info, N.int w, N.int h, N.int mode])

def intOf (body : NExpr) : String := outcomeOf .int body

/-- Each policy check (the owner's display: 5120x1440 physical, DPI 120, work area 5120x1400). -/
def checks : List (String × Bool) :=
  [ ("window.place: windowed 1600x900 is centred on the work area",
      placeOf workInfo 1600 900 0 == "{\"outcome\":\"value\",\"value\":{\"con\":\"host.WindowPlace\",\"tag\":0,\"fields\":[{\"int\":5},{\"int\":1550},{\"int\":113},{\"int\":2020},{\"int\":1174},{\"int\":0}]}}"),
    ("window.place: a restored rectangle off the work area is clamped into it",
      placeOf restoredInfo 1600 900 0 == "{\"outcome\":\"value\",\"value\":{\"con\":\"host.WindowPlace\",\"tag\":0,\"fields\":[{\"int\":5},{\"int\":4120},{\"int\":100},{\"int\":1000},{\"int\":800},{\"int\":0}]}}"),
    ("window.place: an oversize window is cut to the work area",
      placeOf workInfo 8000 2000 0 == "{\"outcome\":\"value\",\"value\":{\"con\":\"host.WindowPlace\",\"tag\":0,\"fields\":[{\"int\":5},{\"int\":0},{\"int\":0},{\"int\":5120},{\"int\":1400},{\"int\":0}]}}"),
    ("window.place: mode 1 is borderless fullscreen over the monitor",
      placeOf workInfo 1600 900 1 == "{\"outcome\":\"value\",\"value\":{\"con\":\"host.WindowPlace\",\"tag\":0,\"fields\":[{\"int\":5},{\"int\":0},{\"int\":0},{\"int\":5120},{\"int\":1440},{\"int\":1}]}}"),
    ("window.applied: the request applies in the foreground outside move and size loops",
      intOf (callE "window.applied" [N.int 2, N.int 1, N.int 0]) == "{\"outcome\":\"value\",\"value\":{\"int\":2}}"),
    ("window.applied: free outside the foreground",
      intOf (callE "window.applied" [N.int 2, N.int 0, N.int 0]) == "{\"outcome\":\"value\",\"value\":{\"int\":0}}"),
    ("window.applied: free during a move or size loop",
      intOf (callE "window.applied" [N.int 2, N.int 1, N.int 1]) == "{\"outcome\":\"value\",\"value\":{\"int\":0}}"),
    ("window.after: escape ends the request",
      intOf (callE "window.after" [N.int 2, N.int 1, N.int 0]) == "{\"outcome\":\"value\",\"value\":{\"int\":0}}"),
    ("window.after: a press from free gives confinement",
      intOf (callE "window.after" [N.int 0, N.int 5, N.int 0]) == "{\"outcome\":\"value\",\"value\":{\"int\":1}}"),
    ("window.after: a request for an out-of-range mode is refused",
      intOf (callE "window.after" [N.int 1, N.int 4, N.int 7]) == "{\"outcome\":\"value\",\"value\":{\"int\":1}}"),
    ("window.look: the look button holds the pointer, release restores the request",
      intOf (callE "window.look" [N.int 0, N.int 1]) == "{\"outcome\":\"value\",\"value\":{\"int\":2}}" &&
      intOf (callE "window.look" [N.int 1, N.int 0]) == "{\"outcome\":\"value\",\"value\":{\"int\":1}}") ]

end WindowPolicyCheck

