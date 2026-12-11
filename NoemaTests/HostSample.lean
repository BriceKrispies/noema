import Codegen.HostEgui
import Codegen.UiModel
/-!
# The sample application of the host runtime (WG-6581, WG-6583)

A code-model module built by hand (the Noema IR to code-model lowering of WG-6697 is not used here): the
state, `init`, `step : State x Event -> StepResult` and `view : State -> View`.  The view-model types and the
`Command` sum come from `Codegen.UiModel` and the runtime declaration, so the printed Rust and the runtime agree
on them.  `step` returns commands as values; it cannot execute one.

The application: a docked layout (controls | canvas), a File menu (reset, copy name, save name), a button that
counts, a numeric field, a text field whose value becomes the window title, and an 8 x 8 pixel canvas drawn by
pointer.  Copy and save need authorities the runtime's default grants do not include, which the sample's trace
shows refused.
-/
open Codegen Codegen.UiModel

namespace NoemaTests.HostSample

def stateTy : Ty := .agg "State"
def cmdTy : Ty := .sum "Command"
def eventTy : Ty := .sum "Event"
def viewTy : Ty := .agg "View"
def resTy : Ty := .agg "StepResult"

def v (x : String) : Ex := .var x
def k32 (n : Nat) : Ex := .int u32 n
def k8 (n : Nat) : Ex := .int u8 n
def ki (n : Nat) : Ex := .int i64 n

def bytes (s : String) : List Ex := s.toList.map fun c => k8 c.toNat
def txt (s : String) : Ex := .mkArr u8 (bytes s)
def lab (s : String) : Ex :=
  match bytes s with
  | f :: rest => .mkAgg "Label" [f, .mkArr u8 rest]
  | [] => .mkAgg "Label" [k8 0, .mkArr u8 []]

def pixelCount : Nat := 64

def stateOf (n name pixels : Ex) : Ex := .mkAgg "State" [n, name, pixels]
def noCmds : Ex := .mkArr cmdTy []
def cmds (cs : List Ex) : Ex := .mkArr cmdTy cs
def res (st cs : Ex) : Ex := .mkAgg "StepResult" [st, cs]
def sn : Ex := .field (v "s") "n"
def sname : Ex := .field (v "s") "name"
def spix : Ex := .field (v "s") "pixels"

def initFn : Func :=
  .mk "init" "init" stateTy [] [] [] "entry"
    [.mk "entry" [.ret (stateOf (ki 0) (txt "untitled") (.mkArr u32 (List.replicate pixelCount (k32 0))))]]

def ifId (n : Nat) (body : List St) : St := .ite (.cmp .eq u32 (v "id") (k32 n) ) body []

def stepFn : Func :=
  .mk "step" "step" resTy [.mk "s" stateTy, .mk "e" eventTy]
    [.mk "id" u32, .mk "num" i64, .mk "t" text, .mk "x" u32, .mk "y" u32, .mk "down" u8] [] "entry"
    [.mk "entry"
      [ .cases "Event" (v "e")
          [ ("Click", ["id"],
              [ ifId 1 [.ret (res (stateOf (.bin .add i64 sn (ki 1)) sname spix)
                  (cmds [.mkSum "Command" "LogWrite" [txt "incremented"]]))] ]),
            ("NumberChanged", ["id", "num"],
              [ ifId 2 [.ret (res (stateOf (v "num") sname spix) noCmds)] ]),
            ("TextChanged", ["id", "t"],
              [ ifId 3 [.ret (res (stateOf sn (v "t") spix) (cmds [.mkSum "Command" "WindowSetTitle" [v "t"]]))] ]),
            ("MenuPick", ["id"],
              [ ifId 10 [.ret (res (.call "init" []) (cmds [.mkSum "Command" "LogWrite" [txt "reset"]]))],
                ifId 11 [.ret (res (v "s") (cmds [.mkSum "Command" "ClipboardWrite" [sname]]))],
                ifId 12 [.ret (res (v "s") (cmds [.mkSum "Command" "StorageWrite" [txt "name", sname]]))] ]),
            ("CanvasPointer", ["id", "x", "y", "down"],
              [ .ite (.cmp .ne u8 (v "down") (k8 0))
                  [ .ite (.cmp .lt u32 (v "x") (k32 8))
                      [ .ite (.cmp .lt u32 (v "y") (k32 8))
                          [ .ret (res (stateOf sn sname
                              (.arrSet u32 spix (.conv (.uint 64) u32 (.bin .add u32 (.bin .mul u32 (v "y") (k32 8)) (v "x")))
                                (.int u32 4278255360))) noCmds) ]
                          [] ]
                      [] ]
                  [] ]) ]
          [],
        .ret (res (v "s") noCmds) ]]

def item (id : Nat) (l : String) : Ex := .mkAgg "MenuItem" [k32 id, lab l, k8 1]

def viewFn : Func :=
  .mk "view" "view" viewTy [.mk "s" stateTy] [] [] "entry"
    [.mk "entry"
      [ .ret (.mkAgg "View"
          [ .mkArr (.agg "Menu")
              [.mkAgg "Menu" [lab "File", .mkArr (.agg "MenuItem") [item 10 "Reset", item 11 "Copy name", item 12 "Save name"]]],
            .mkSum "Dock" "Split"
              [ k8 0, k32 300,
                .mkSum "Dock" "Leaf"
                  [ lab "Controls",
                    .mkSum "Widget" "Column"
                      [ .mkArr widgetTy
                          [ .mkSum "Widget" "Text" [txt "Counter"],
                            .mkSum "Widget" "Button" [k32 1, lab "Increment", txt "Increment"],
                            .mkSum "Widget" "Number" [k32 2, lab "Counter value", sn, .bin .sub i64 (ki 0) (ki 1000), ki 1000],
                            .mkSum "Widget" "Field" [k32 3, lab "Name", sname] ] ] ],
                .mkSum "Dock" "Leaf"
                  [ lab "Canvas",
                    .mkSum "Widget" "Canvas" [k32 4, lab "Drawing canvas", k32 8, k32 8, spix] ] ],
            sname ]) ]]

def sampleModule (rt : TrustedRuntime) : Module :=
  .mk (UiModel.decls ++
    [ TrustedRuntime.commandDecl rt,
      .aggregate "State" [("n", i64), ("name", text), ("pixels", .array u32)],
      .aggregate "StepResult" [("state", stateTy), ("commands", .array cmdTy)],
      .func initFn, .func stepFn, .func viewFn ])

def sample : Module := sampleModule Codegen.HostEgui.runtime

/-! Negative fixtures: each builds one interactive widget without a usable label. -/

def badModule (body : Ex) : Module :=
  .mk [.func (.mk "bad" "bad" widgetTy [] [] [] "entry" [.mk "entry" [.ret body]])]

/-- a button with no label field at all -/
def noLabel : Module := badModule (.mkSum "Widget" "Button" [k32 1, txt "Go"])
/-- a button whose label is a bare byte array -/
def arrayLabel : Module := badModule (.mkSum "Widget" "Button" [k32 1, txt "Go", txt "Go"])
/-- a numeric field with an empty (zero-first) label -/
def emptyLabel : Module :=
  badModule (.mkSum "Widget" "Number" [k32 2, .mkAgg "Label" [k8 0, .mkArr u8 []], ki 0, ki 0, ki 9])
/-- a menu item with no label -/
def noMenuLabel : Module :=
  .mk [.func (.mk "bad" "bad" (.agg "MenuItem") [] [] [] "entry" [.mk "entry" [.ret (.mkAgg "MenuItem" [k32 1, k8 1])]])]

end NoemaTests.HostSample
