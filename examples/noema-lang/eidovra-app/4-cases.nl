module eid.impl.

def $cmd.show :: arrow(adt($Command, []), [], str).
$cmd.show(WindowSetTitle(T)) := prim(strAppend, [lit(str("window.set_title ")), T]).
$cmd.show(ClipboardWrite(T)) := prim(strAppend, [lit(str("clipboard.write ")), T]).
$cmd.show(LogWrite(T)) := prim(strAppend, [lit(str("log.write ")), T]).
$cmd.show(StorageWrite(K, T)) := prim(strAppend, [prim(strAppend, [lit(str("storage.write ")), K]), prim(strAppend, [lit(str(" ")), T])]).
$cmd.show(StoreAppend(Id, T)) :=
    prim(strAppend, [prim(strAppend, [lit(str("store.append ")), prim(strOfInt, [prim(u64ToInt, [Id])])]), prim(strAppend, [lit(str(" ")), T])]).
$cmd.show(TimerWakeAt(T)) := prim(strAppend, [lit(str("timer.wake_at ")), prim(strOfInt, [prim(u64ToInt, [T])])]).
$cmd.show(TimerCancel()) := lit(str("timer.cancel")).
$cmd.show(WindowClose()) := lit(str("window.close")).

def $case.cmds :: arrow(array(adt($Command, [])), [], str).
$case.cmds(Cs) :=
    prim(arrFold(adt($Command, []), str),
         [Cs, lit(str("")),
          fn(_, Acc, str, [], arrow(adt($Command, []), [], str),
             fn(_, C, adt($Command, []), [], str,
                prim(strAppend, [Acc, prim(strAppend, [lit(str(" [")), prim(strAppend, [app(ref($cmd.show), C), lit(str("]"))])])])))]).

def $case.line :: arrow(adt($Out, []), [], str).
$case.line(Mk(S, Cs)) :=
    prim(strAppend,
         [prim(strAppend,
               [prim(strAppend, [app(ref(ui:statusbar.app), S), lit(str(" | "))]),
                case(app(ref($st.ui), S), [[_, _, _, _, _, Msg] => Msg])]),
          prim(strAppend,
               [prim(strAppend, [lit(str(" | sprites ")),
                                 prim(strOfInt, [prim(arrLen(adt($Sprite, [])), [app(ref($doc.sprites), app(ref($st.doc), S))])])]),
                app(ref($case.cmds), Cs)])]).

def $case.out_state :: arrow(adt($Out, []), [], adt($AppState, [])).
$case.out_state(Mk(S, _)) := S.

def $case.sized :: arrow(i64, [], arrow(i64, [], adt($AppState, []))).
$case.sized(W, H) :=
    S is ref($app.init),
    app(ref($st.with_ui), S, app(ref($ui.with_h), app(ref($ui.with_w), app(ref($st.ui), S), W), H)).

def $case.create_line :: arrow(adt($AppState, []), [], str).
$case.create_line(S) :=
    app(ref($case.line), app(ref($app.step), S, lit(u64(1000)), con($Event, [], 'MenuPick', [lit(u32(10))]))).

def $case.sprite_sizes :: arrow(unit, [], str).
$case.sprite_sizes(_) :=
    L1 is app(ref($case.create_line), app(ref($case.sized), lit(i64(65535)), lit(i64(256)))),
    L2 is app(ref($case.create_line), app(ref($case.sized), lit(i64(4096)), lit(i64(4096)))),
    L3 is app(ref($case.create_line), app(ref($case.sized), lit(i64(65536)), lit(i64(1)))),
    L4 is app(ref($case.create_line), app(ref($case.sized), lit(i64(4097)), lit(i64(4096)))),
    L5 is app(ref($case.create_line), app(ref($case.sized), lit(i64(0)), lit(i64(1)))),
    L6 is app(ref($case.create_line), app(ref($case.sized), lit(i64(1)), lit(i64(0)))),
    prim(strAppend, [prim(strAppend, [prim(strAppend, [L1, lit(str("\n"))]), prim(strAppend, [L2, lit(str("\n"))])]),
         prim(strAppend, [prim(strAppend, [prim(strAppend, [L3, lit(str("\n"))]), prim(strAppend, [L4, lit(str("\n"))])]),
                          prim(strAppend, [prim(strAppend, [L5, lit(str("\n"))]), L6])])]).

def $case.named :: arrow(str, [], adt($AppState, [])).
$case.named(N) :=
    S is ref($app.init),
    app(ref($st.with_ui), S, app(ref($ui.with_name), app(ref($st.ui), S), N)).

def $case.rep :: arrow(str, [], arrow(int, [], str)).
$case.rep(S, N) :=
    ( prim(intLe, [N, lit(int(0))]) -> lit(str(""))
    ; prim(strAppend, [S, app(ref($case.rep), S, prim(intSub, [N, lit(int(1))]))]) ).

def $case.names :: arrow(unit, [], str).
$case.names(_) :=
    L1 is app(ref($case.create_line), app(ref($case.named), lit(str("a")))),
    L2 is app(ref($case.create_line), app(ref($case.named), lit(str("")))),
    L3 is app(ref($case.create_line), app(ref($case.named), app(ref($case.rep), lit(str("n")), lit(int(128))))),
    L4 is app(ref($case.create_line), app(ref($case.named), app(ref($case.rep), lit(str("n")), lit(int(129))))),
    L5 is app(ref($case.create_line), app(ref($case.named), lit(str("tab\tinside")))),
    L6 is app(ref($case.create_line), app(ref($case.named), lit(str("Sprite 1 é")))),
    prim(strAppend, [prim(strAppend, [prim(strAppend, [L1, lit(str("\n"))]), prim(strAppend, [L2, lit(str("\n"))])]),
         prim(strAppend, [prim(strAppend, [prim(strAppend, [L3, lit(str("\n"))]), prim(strAppend, [L4, lit(str("\n"))])]),
                          prim(strAppend, [prim(strAppend, [L5, lit(str("\n"))]), L6])])]).

def $case.moded :: arrow(adt(type:ColorMode, []), [], adt($AppState, [])).
$case.moded(M) :=
    S is ref($app.init),
    app(ref($st.with_ui), S, app(ref($ui.with_mode), app(ref($st.ui), S), M)).

def $case.palette_line :: arrow(adt($AppState, []), [], str).
$case.palette_line(S) :=
    S1 is app(ref($case.out_state),
              app(ref($app.step), S, lit(u64(0)),
                  con($Event, [], 'CanvasPointer', [lit(u32(4)), lit(u32(3)), lit(u32(0)), lit(bool(true))]))),
    S2 is app(ref($case.out_state),
              app(ref($app.step), S1, lit(u64(0)),
                  con($Event, [], 'CanvasPointer', [lit(u32(4)), lit(u32(7)), lit(u32(1)), lit(bool(true))]))),
    Px is app(ref($pal.pixels), app(ref($app.palette), S)),
    prim(strAppend,
         [prim(strAppend, [prim(strAppend, [lit(str("entries ")), prim(strOfInt, [prim(arrLen(u32), [Px])])]), lit(str(" | "))]),
          prim(strAppend, [prim(strAppend, [app(ref($app.selected_text), S1), lit(str(" | "))]), app(ref($app.selected_text), S2)])]).

def $case.palettes :: arrow(unit, [], str).
$case.palettes(_) :=
    L1 is app(ref($case.palette_line), app(ref($case.moded), con(type:ColorMode, [], 'Rgba', []))),
    L2 is app(ref($case.palette_line), app(ref($case.moded), con(type:ColorMode, [], 'Grayscale', []))),
    L3 is app(ref($case.palette_line),
              app(ref($case.moded), con(type:ColorMode, [], 'Indexed', [con(type:PaletteIndex, [], 'Mk', [lit(u8(3))])]))),
    L4 is app(ref($case.palette_line),
              app(ref($case.moded), con(type:ColorMode, [], 'Indexed', [con(type:PaletteIndex, [], 'Mk', [lit(u8(200))])]))),
    prim(strAppend, [prim(strAppend, [prim(strAppend, [L1, lit(str("\n"))]), prim(strAppend, [L2, lit(str("\n"))])]),
                     prim(strAppend, [prim(strAppend, [L3, lit(str("\n"))]), L4])]).

def $case.flagged :: arrow(bool, [], arrow(bool, [], arrow(bool, [], str))).
$case.flagged(Quit, Saving, Dirty) :=
    S0 is ref($app.init),
    Ses is app(ref($st.session), S0),
    Fl is ( Saving
            -> prim(arrPush(adt($Flight, [])),
                    [prim(arrEmpty(adt($Flight, [])), []), con($Flight, [], 'Mk', [lit(u64(1)), con($EffKind, [], 'Store', [])])])
            ;  prim(arrPush(adt($Flight, [])),
                    [prim(arrEmpty(adt($Flight, [])), []), con($Flight, [], 'Mk', [lit(u64(1)), con($EffKind, [], 'Wake', [])])]) ),
    S1 is app(ref($st.with_session), S0, app(ref($ses.with_quit), app(ref($ses.with_flights), Ses, Fl), Quit)),
    S2 is app(ref($st.with_doc), S1, app(ref($doc.with_dirty), app(ref($st.doc), S1), Dirty)),
    app(ref(ui:statusbar.app), S2).

def $case.status_precedence :: arrow(unit, [], str).
$case.status_precedence(_) :=
    T is lit(bool(true)),
    F is lit(bool(false)),
    L1 is app(ref($case.flagged), T, T, T),
    L2 is app(ref($case.flagged), F, T, T),
    L3 is app(ref($case.flagged), F, T, F),
    L4 is app(ref($case.flagged), F, F, T),
    L5 is app(ref($case.flagged), F, F, F),
    prim(strAppend, [prim(strAppend, [prim(strAppend, [L1, lit(str(", "))]), prim(strAppend, [L2, lit(str(", "))])]),
                     prim(strAppend, [prim(strAppend, [prim(strAppend, [L3, lit(str(", "))]), prim(strAppend, [L4, lit(str(", "))])]), L5])]).

def $case.ev_store_done :: arrow(u64, [], adt($Event, [])).
$case.ev_store_done(Id) := con($Event, [], 'StoreDone', [Id]).

def $case.autosave_wake :: arrow(unit, [], str).
$case.autosave_wake(_) :=
    O1 is app(ref($app.step), ref($app.init), lit(u64(1000)), con($Event, [], 'MenuPick', [lit(u32(10))])),
    O2 is app(ref($app.step), app(ref($case.out_state), O1), lit(u64(1400)), app(ref($case.ev_store_done), lit(u64(1)))),
    O3 is app(ref($app.step), app(ref($case.out_state), O2), lit(u64(5999)), con($Event, [], 'Tick', [])),
    O4 is app(ref($app.step), app(ref($case.out_state), O3), lit(u64(6000)), con($Event, [], 'Tick', [])),
    O5 is app(ref($app.step), app(ref($case.out_state), O4), lit(u64(6400)), app(ref($case.ev_store_done), lit(u64(2)))),
    O6 is app(ref($app.step), app(ref($case.out_state), O5), lit(u64(7000)), con($Event, [], 'MenuPick', [lit(u32(11))])),
    prim(strAppend,
         [prim(strAppend,
               [prim(strAppend, [app(ref($case.line), O1), lit(str("\n"))]),
                prim(strAppend, [app(ref($case.line), O2), lit(str("\n"))])]),
          prim(strAppend,
               [prim(strAppend, [prim(strAppend, [app(ref($case.line), O3), lit(str("\n"))]), prim(strAppend, [app(ref($case.line), O4), lit(str("\n"))])]),
                prim(strAppend, [prim(strAppend, [app(ref($case.line), O5), lit(str("\n"))]), app(ref($case.line), O6)])])]).

def $case.view_line :: arrow(adt($AppState, []), [], str).
$case.view_line(S) :=
    case(app(ref($app.view), S),
         [[Menus, _, Status] =>
            case(prim(arrGet(adt($Menu, [])), [Menus, lit(int(0))]),
                 [[_, Items] =>
                    ( T1 is prim(strAppend, [lit(str("menus ")), prim(strOfInt, [prim(arrLen(adt($Menu, [])), [Menus])])]),
                      T2 is prim(strAppend, [prim(strAppend, [T1, lit(str(", file items "))]),
                                             prim(strOfInt, [prim(arrLen(adt($MenuItem, [])), [Items])])]),
                      prim(strAppend, [prim(strAppend, [T2, lit(str(", status "))]), Status]) )])]).

def $case.view_init :: arrow(unit, [], str).
$case.view_init(_) := app(ref($case.view_line), ref($app.init)).

note $case.sprite_sizes :: doc("AC-ASE-498.1: the size bounds through the application's step (65535 x 256 and 4096 x 4096 accepted, 65536 x 1, 4097 x 4096, 0 x 1 and 1 x 0 refused as sprite.invalid_size)").
note $case.names :: doc("cmd:sprite.create row 3 (REQ-ASE-404): an empty name, 128 and 129 bytes, a control character, a non-ASCII name").
note $case.palettes :: doc("AC-RAS-020.4: the default palette of each colour mode has 16 entries and an Indexed mode's transparent index is entry t").
note $case.status_precedence :: doc("ui:statusbar.app rows 1 to 4: Quitting outranks Saving, Saving outranks Unsaved changes, Ready otherwise").
note $case.autosave_wake :: doc("transition.wake and the Store effect: a sprite is created, its history_append completes, the autosave timer fires at its due time, completes, and Quit; commands in the order step returns them").
note $case.view_init :: doc("the initial view: one menu with two items and the Ready status").
