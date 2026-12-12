module eid.impl.

def $label.mk :: arrow(str, [], adt($Label, [])).
$label.mk(S) :=
    con($Label, [], 'Mk',
        [prim(strByteAt, [S, lit(int(0))]),
         prim(strSlice, [S, lit(int(1)), prim(intSub, [prim(strByteLen, [S]), lit(int(1))])])]).

def $mode.name :: arrow(adt(type:ColorMode, []), [], str).
$mode.name(Rgba()) := lit(str("RGBA")).
$mode.name(Grayscale()) := lit(str("Grayscale")).
$mode.name(Indexed(Mk(T))) :=
    prim(strAppend, [lit(str("Indexed, transparent ")), prim(strOfInt, [prim(iToInt(u8), [T])])]).

def $pal.shl :: arrow(u8, [], arrow(u32, [], u32)).
$pal.shl(B, N) := prim(iBin(shl, u32), [prim(iConv(u8, u32), [B]), N]).

def $pal.pixel :: arrow(adt(type:PaletteEntry, []), [], u32).
$pal.pixel(Mk(Mk(R, G, B, A), _)) :=
    prim(iBin(or, u32),
         [prim(iBin(or, u32),
               [prim(iBin(or, u32), [prim(iConv(u8, u32), [R]), app(ref($pal.shl), G, lit(u32(8)))]),
                app(ref($pal.shl), B, lit(u32(16)))]),
          app(ref($pal.shl), A, lit(u32(24)))]).

def $pal.entries :: arrow(adt(type:Palette, []), [], array(adt(type:PaletteEntry, []))).
$pal.entries(Mk(Es)) := Es.

def $pal.pixels :: arrow(adt(type:Palette, []), [], array(u32)).
$pal.pixels(P) :=
    prim(arrMap(adt(type:PaletteEntry, []), u32), [app(ref($pal.entries), P), ref($pal.pixel)]).

def $app.palette :: arrow(adt($AppState, []), [], adt(type:Palette, [])).
$app.palette(Mk(Mk(_, _, _, Mode, _, _), Mk(Ss, _, _), _)) :=
    N is prim(arrLen(adt($Sprite, [])), [Ss]),
    ( prim(intEq, [N, lit(int(0))])
      -> app(ref($palette.default), Mode)
      ;  case(prim(arrGet(adt($Sprite, [])), [Ss, prim(intSub, [N, lit(int(1))])]),
              [[_, _, _, _, _, _, _, P] => P]) ).

def $str.cat :: arrow(str, [], arrow(str, [], str)).
$str.cat(A, B) := prim(strAppend, [A, B]).

def $num.text :: arrow(u8, [], str).
$num.text(X) := prim(strOfInt, [prim(iToInt(u8), [X])]).

def $rgba.text :: arrow(adt(type:Rgba8, []), [], str).
$rgba.text(Mk(R, G, B, A)) :=
    T1 is app(ref($str.cat), lit(str("rgba(")), app(ref($num.text), R)),
    T2 is app(ref($str.cat), app(ref($str.cat), T1, lit(str(","))), app(ref($num.text), G)),
    T3 is app(ref($str.cat), app(ref($str.cat), T2, lit(str(","))), app(ref($num.text), B)),
    T4 is app(ref($str.cat), app(ref($str.cat), T3, lit(str(","))), app(ref($num.text), A)),
    app(ref($str.cat), T4, lit(str(")"))).

def $app.selected_text :: arrow(adt($AppState, []), [], str).
$app.selected_text(S) :=
    Es is app(ref($pal.entries), app(ref($app.palette), S)),
    I is case(S, [[Ui, _, _] => case(Ui, [[_, _, _, _, Sel, _] => prim(iToInt(u32), [Sel])])]),
    ( prim(intLt, [I, prim(arrLen(adt(type:PaletteEntry, [])), [Es])])
      -> case(prim(arrGet(adt(type:PaletteEntry, [])), [Es, I]),
              [[C, _] =>
                 app(ref($str.cat),
                     app(ref($str.cat), app(ref($str.cat), lit(str("Selected ")), prim(strOfInt, [I])), lit(str(": "))),
                     app(ref($rgba.text), C))])
      ;  lit(str("No palette entry selected")) ).

def $app.sprite_info :: arrow(adt($AppState, []), [], str).
$app.sprite_info(Mk(_, Mk(Ss, _, _), _)) :=
    N is prim(arrLen(adt($Sprite, [])), [Ss]),
    ( prim(intEq, [N, lit(int(0))])
      -> lit(str("No sprite yet: choose File, New sprite"))
      ;  case(prim(arrGet(adt($Sprite, [])), [Ss, prim(intSub, [N, lit(int(1))])]),
              [[_, _, _, Name, W, H, M, _] =>
                 ( T1 is app(ref($str.cat), app(ref($str.cat), lit(str("Sprite ")), Name), lit(str(": "))),
                 T2 is app(ref($str.cat), app(ref($str.cat), T1, prim(strOfInt, [W])), lit(str(" x "))),
                 app(ref($str.cat), app(ref($str.cat), T2, prim(strOfInt, [H])),
                     app(ref($str.cat), lit(str(", ")), app(ref($mode.name), M))) )]) ).

def $status.quit :: arrow(adt($AppState, []), [], bool).
$status.quit(Mk(_, _, Mk(_, _, _, _, Q))) := Q.

def $status.dirty :: arrow(adt($AppState, []), [], bool).
$status.dirty(Mk(_, Mk(_, _, D), _)) := D.

def $flight.is_store :: arrow(adt($Flight, []), [], bool).
$flight.is_store(Mk(_, Store())) := lit(bool(true)).
$flight.is_store(Mk(_, Wake())) := lit(bool(false)).

def $status.saving :: arrow(adt($AppState, []), [], bool).
$status.saving(Mk(_, _, Mk(_, Fs, _, _, _))) :=
    prim(arrFold(adt($Flight, []), bool),
         [Fs, lit(bool(false)),
          fn(_, Acc, bool, [], arrow(adt($Flight, []), [], bool),
             fn(_, F, adt($Flight, []), [], bool,
                prim(boolOr, [Acc, app(ref($flight.is_store), F)])))]).

def ui:statusbar.app :: arrow(adt($AppState, []), [], str).
ui:statusbar.app(S) :=
    ( app(ref($status.quit), S) -> lit(str("Quitting…"))
    ; app(ref($status.saving), S) -> lit(str("Saving…"))
    ; app(ref($status.dirty), S) -> lit(str("Unsaved changes"))
    ; lit(str("Ready")) ).

def $view.controls :: arrow(adt($AppState, []), [], adt($Widget, [])).
$view.controls(Mk(Mk(W, H, N, M, _, _), _, _)) :=
    A0 is prim(arrEmpty(adt($Widget, [])), []),
    A1 is prim(arrPush(adt($Widget, [])), [A0, con($Widget, [], 'Text', [lit(str("Width in pixels (1 to 65535, at most 16777216 pixels in all)"))])]),
    A2 is prim(arrPush(adt($Widget, [])), [A1, con($Widget, [], 'Number',
            [lit(u32(1)), app(ref($label.mk), lit(str("Sprite width"))), W, lit(i64(0)), lit(i64(70000))])]),
    A3 is prim(arrPush(adt($Widget, [])), [A2, con($Widget, [], 'Text', [lit(str("Height in pixels"))])]),
    A4 is prim(arrPush(adt($Widget, [])), [A3, con($Widget, [], 'Number',
            [lit(u32(2)), app(ref($label.mk), lit(str("Sprite height"))), H, lit(i64(0)), lit(i64(70000))])]),
    A5 is prim(arrPush(adt($Widget, [])), [A4, con($Widget, [], 'Text', [lit(str("Name"))])]),
    A6 is prim(arrPush(adt($Widget, [])), [A5, con($Widget, [], 'Field',
            [lit(u32(3)), app(ref($label.mk), lit(str("Sprite name"))), N])]),
    A7 is prim(arrPush(adt($Widget, [])), [A6, con($Widget, [], 'Button',
            [lit(u32(5)), app(ref($label.mk), lit(str("Cycle colour mode"))),
             prim(strAppend, [lit(str("Colour mode: ")), app(ref($mode.name), M)])])]),
    A8 is prim(arrPush(adt($Widget, [])), [A7, con($Widget, [], 'Button',
            [lit(u32(6)), app(ref($label.mk), lit(str("Create sprite"))), lit(str("Create sprite"))])]),
    con($Widget, [], 'Column', [A8]).

def $view.palette :: arrow(adt($AppState, []), [], adt($Widget, [])).
$view.palette(S) :=
    P is app(ref($app.palette), S),
    Px is app(ref($pal.pixels), P),
    A0 is prim(arrEmpty(adt($Widget, [])), []),
    A1 is prim(arrPush(adt($Widget, [])), [A0, con($Widget, [], 'Canvas',
            [lit(u32(4)), app(ref($label.mk), lit(str("Palette swatches"))), lit(u32(8)),
             prim(iOfInt(u32), [prim(intDiv, [prim(arrLen(u32), [Px]), lit(int(8))])]), Px])]),
    A2 is prim(arrPush(adt($Widget, [])), [A1, con($Widget, [], 'Text', [app(ref($app.selected_text), S)])]),
    A3 is prim(arrPush(adt($Widget, [])), [A2, con($Widget, [], 'Text', [app(ref($app.sprite_info), S)])]),
    A4 is prim(arrPush(adt($Widget, [])), [A3, con($Widget, [], 'Text', [case(S, [[Ui, _, _] => case(Ui, [[_, _, _, _, _, Msg] => Msg])])])]),
    con($Widget, [], 'Column', [A4]).

def $app.view :: arrow(adt($AppState, []), [], adt($View, [])).
$app.view(S) :=
    Items0 is prim(arrEmpty(adt($MenuItem, [])), []),
    Items1 is prim(arrPush(adt($MenuItem, [])), [Items0, con($MenuItem, [], 'Mk',
            [lit(u32(10)), app(ref($label.mk), lit(str("New sprite"))), lit(bool(true))])]),
    Items2 is prim(arrPush(adt($MenuItem, [])), [Items1, con($MenuItem, [], 'Mk',
            [lit(u32(11)), app(ref($label.mk), lit(str("Quit"))), lit(bool(true))])]),
    Menus is prim(arrPush(adt($Menu, [])), [prim(arrEmpty(adt($Menu, [])), []),
            con($Menu, [], 'Mk', [app(ref($label.mk), lit(str("File"))), Items2])]),
    con($View, [], 'Mk',
        [Menus,
         con($Dock, [], 'Split',
             [lit(u8(0)), lit(u32(400)),
              con($Dock, [], 'Leaf', [app(ref($label.mk), lit(str("New sprite"))), app(ref($view.controls), S)]),
              con($Dock, [], 'Leaf', [app(ref($label.mk), lit(str("Palette"))), app(ref($view.palette), S)])]),
         app(ref(ui:statusbar.app), S)]).

note ui:statusbar.app :: satisfies([REQ-UI-122]).
note ui:statusbar.app :: doc("Text table ui:statusbar.app of panel-registry.md section 2: the first row whose condition holds gives the text, Quitting outranks Saving, Saving outranks Unsaved changes, Ready otherwise.").
note ui:statusbar.app :: assumes(["quit_requested(Status), saving(State) and project_dirty(Ctx) are read from the slice's AppState fields quit, the in-flight Store effects and the document's dirty flag; the Status query and the derived menu context are not modelled"]).
