import Noema.Build.Named
import Noema.Authority.Host
/-!
# Window policy as Noema definitions (WG-6286, M3)

The Windows conventions a window follows, written as Noema definitions (the named construction
vocabulary of `Noema.Build.Named`) so that they are type-checked, lowered and compiled to C by
Noema's backend like any other program. The executor (`codegen/runtime/noema_win.c`) only moves
windows and reports facts; every decision below is here.

* `window.place`: the outer rectangle and style of a window, from the facts of `host.window.info`
  (`Noema.Authority.WindowInfoTy`), the requested client size (logical pixels) and the mode.
  Per-monitor v2 DPI: the client size is scaled by the monitor's DPI, and the frame that
  `AdjustWindowRectExForDpi` reports is added. The size is cut to the work area. A restored
  windowed rectangle is used when one exists and is clamped into the work area; otherwise the
  window is centred on the work area. Mode 1 (Alt+Enter) is borderless fullscreen over the whole
  monitor rectangle (style 1); mode 0 is the windowed placement (style 0).
* `window.applied`: the pointer capture mode that applies right now. The requested mode applies
  only while the window is the foreground and no move or size loop runs.
* `window.after`: the requested mode after an event. Escape, focus loss and closing end the
  request; a client-area press gives consent to confinement; a new request sets the mode.

Encoding. Every value is an integer (`Ty.int`); a mode is 0 free, 1 confined to the client area,
2 held at the centre. Events for `window.after` are 1 escape (key down), 2 focus lost, 3 window
closed, 4 a request (the argument is the mode), 5 a client-area press. Booleans are 0 and 1.

Scope. These definitions are pure. The event stream, the handles and the calls that apply the
results are the executor's (`host.window.*` and `host.input.*`, `Noema.Authority.Kind`).
-/
namespace Noema.Host.Window

open Noema Noema.Authority

/-- The integer type of every policy value. -/
def iTy : Ty := .int

/-- `a -> b -> ... -> r` from a list of argument types. -/
def fnTy : List Ty → Ty → Ty
  | [], r => r
  | a :: as, r => .arrow a [] (fnTy as r)

/-- Curried lambdas over `params`, each with its type, around `body` of type `res`. -/
def lams : List (String × Ty) → Ty → NExpr → NExpr
  | [], _, body => body
  | (x, d) :: xs, res, body =>
    .fn "_self" x d [] (fnTy (xs.map (·.2)) res) (lams xs res body)

def minE (a b : NExpr) : NExpr := .ite (N.lt a b) a b
def maxE (a b : NExpr) : NExpr := .ite (N.lt a b) b a
def divE (a b : NExpr) : NExpr := .prim .intDiv [a, b]
def clampE (p lo hi : NExpr) : NExpr := maxE lo (minE p hi)

/-- The fields of `host.WindowInfo`, first field first (`Noema.Authority.WindowInfoTy`). -/
def infoFields : List String :=
  ["wl", "wt", "wr", "wb", "ml", "mt", "mr", "mb", "dpi", "fw", "fh", "sl", "st", "sr", "sb", "sok"]

/-- `window.place(handle, info, width, height, mode)`: a `host.WindowPlace`. -/
def placeBody : NExpr :=
  .case (N.v "info") [(infoFields,
    -- physical client size: round(logical * dpi / 96), then the frame at that DPI
    .letE "pw" (divE (N.add (N.mul (N.v "width") (N.v "dpi")) (N.int 48)) (N.int 96)) <|
    .letE "ph" (divE (N.add (N.mul (N.v "height") (N.v "dpi")) (N.int 48)) (N.int 96)) <|
    .letE "aw" (N.sub (N.v "wr") (N.v "wl")) <|
    .letE "ah" (N.sub (N.v "wb") (N.v "wt")) <|
    -- the windowed outer size, cut to the work area
    .letE "ow" (minE (N.add (N.v "pw") (N.v "fw")) (N.v "aw")) <|
    .letE "oh" (minE (N.add (N.v "ph") (N.v "fh")) (N.v "ah")) <|
    -- restored rectangle, sized to the work area and clamped into it
    .letE "rw" (minE (N.sub (N.v "sr") (N.v "sl")) (N.v "aw")) <|
    .letE "rh" (minE (N.sub (N.v "sb") (N.v "st")) (N.v "ah")) <|
    .letE "rx" (clampE (N.v "sl") (N.v "wl") (N.sub (N.v "wr") (N.v "rw"))) <|
    .letE "ry" (clampE (N.v "st") (N.v "wt") (N.sub (N.v "wb") (N.v "rh"))) <|
    -- centred on the work area
    .letE "cx" (N.add (N.v "wl") (divE (N.sub (N.v "aw") (N.v "ow")) (N.int 2))) <|
    .letE "cy" (N.add (N.v "wt") (divE (N.sub (N.v "ah") (N.v "oh")) (N.int 2))) <|
    .ite (N.eq (N.v "mode") (N.int 1))
      -- borderless fullscreen over the monitor rectangle
      (.con WindowPlaceTy [] 0 [N.v "handle", N.v "ml", N.v "mt",
        N.sub (N.v "mr") (N.v "ml"), N.sub (N.v "mb") (N.v "mt"), N.int 1])
      (.ite (N.eq (N.v "sok") (N.int 1))
        (.con WindowPlaceTy [] 0 [N.v "handle", N.v "rx", N.v "ry", N.v "rw", N.v "rh", N.int 0])
        (.con WindowPlaceTy [] 0 [N.v "handle", N.v "cx", N.v "cy", N.v "ow", N.v "oh", N.int 0])))]

/-- The placement definition: the arguments are the handle, the info record, the logical client
width and height and the mode. -/
def placeDef : DefId × Ty × NExpr :=
  ("window.place",
   fnTy [iTy, .adt WindowInfoTy [], iTy, iTy, iTy] (.adt WindowPlaceTy []),
   lams [("handle", iTy), ("info", .adt WindowInfoTy []), ("width", iTy), ("height", iTy), ("mode", iTy)]
     (.adt WindowPlaceTy []) placeBody)

/-- Pointer capture: the mode that applies (`requested` while foreground and not in a move or size
loop, free otherwise). -/
def appliedDef : DefId × Ty × NExpr :=
  ("window.applied", fnTy [iTy, iTy, iTy] iTy,
   lams [("requested", iTy), ("foreground", iTy), ("loop", iTy)] iTy
     (.ite (N.eq (N.v "foreground") (N.int 1))
       (.ite (N.eq (N.v "loop") (N.int 0)) (N.v "requested") (N.int 0))
       (N.int 0)))

/-- Pointer capture: the requested mode after an event (see the module comment for the codes). -/
def afterBody : NExpr :=
  .ite (N.eq (N.v "event") (N.int 1)) (N.int 0)
  (.ite (N.eq (N.v "event") (N.int 2)) (N.int 0)
  (.ite (N.eq (N.v "event") (N.int 3)) (N.int 0)
  (.ite (N.eq (N.v "event") (N.int 4))
    (.ite (N.le (N.int 0) (N.v "arg")) (.ite (N.le (N.v "arg") (N.int 2)) (N.v "arg") (N.v "requested"))
      (N.v "requested"))
  (.ite (N.eq (N.v "event") (N.int 5))
    (.ite (N.eq (N.v "requested") (N.int 0)) (N.int 1) (N.v "requested"))
    (N.v "requested")))))

def afterDef : DefId × Ty × NExpr :=
  ("window.after", fnTy [iTy, iTy, iTy] iTy,
   lams [("requested", iTy), ("event", iTy), ("arg", iTy)] iTy afterBody)

/-- Look-button consent: while the look button is held the pointer is held (2), whatever was
requested; when it is released the requested mode applies again. -/
def lookDef : DefId × Ty × NExpr :=
  ("window.look", fnTy [iTy, iTy] iTy,
   lams [("requested", iTy), ("lookDown", iTy)] iTy
     (.ite (N.eq (N.v "lookDown") (N.int 1)) (N.int 2) (N.v "requested")))

/-- Every policy definition, for a snapshot. -/
def defs : List (DefId × Ty × NExpr) := [placeDef, appliedDef, afterDef, lookDef]

end Noema.Host.Window
