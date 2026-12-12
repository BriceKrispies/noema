module eid.impl.

def $out.of :: arrow(adt($AppState, []), [], adt($Out, [])).
$out.of(S) := con($Out, [], 'Mk', [S, prim(arrEmpty(adt($Command, [])), [])]).

def $out.push :: arrow(adt($Out, []), [], arrow(adt($Command, []), [], adt($Out, []))).
$out.push(Mk(S, Cs), C) := con($Out, [], 'Mk', [S, prim(arrPush(adt($Command, [])), [Cs, C])]).

def $st.ui :: arrow(adt($AppState, []), [], adt($Ui, [])).
$st.ui(Mk(U, _, _)) := U.
def $st.doc :: arrow(adt($AppState, []), [], adt($Doc, [])).
$st.doc(Mk(_, D, _)) := D.
def $st.session :: arrow(adt($AppState, []), [], adt($Session, [])).
$st.session(Mk(_, _, X)) := X.
def $st.with_ui :: arrow(adt($AppState, []), [], arrow(adt($Ui, []), [], adt($AppState, []))).
$st.with_ui(Mk(_, D, X), U) := con($AppState, [], 'Mk', [U, D, X]).
def $st.with_doc :: arrow(adt($AppState, []), [], arrow(adt($Doc, []), [], adt($AppState, []))).
$st.with_doc(Mk(U, _, X), D) := con($AppState, [], 'Mk', [U, D, X]).
def $st.with_session :: arrow(adt($AppState, []), [], arrow(adt($Session, []), [], adt($AppState, []))).
$st.with_session(Mk(U, D, _), X) := con($AppState, [], 'Mk', [U, D, X]).

def $ui.w :: arrow(adt($Ui, []), [], i64).
$ui.w(Mk(W, _, _, _, _, _)) := W.
def $ui.h :: arrow(adt($Ui, []), [], i64).
$ui.h(Mk(_, H, _, _, _, _)) := H.
def $ui.name :: arrow(adt($Ui, []), [], str).
$ui.name(Mk(_, _, N, _, _, _)) := N.
def $ui.mode :: arrow(adt($Ui, []), [], adt(type:ColorMode, [])).
$ui.mode(Mk(_, _, _, M, _, _)) := M.
def $ui.with_w :: arrow(adt($Ui, []), [], arrow(i64, [], adt($Ui, []))).
$ui.with_w(Mk(_, H, N, M, Sel, Msg), W) := con($Ui, [], 'Mk', [W, H, N, M, Sel, Msg]).
def $ui.with_h :: arrow(adt($Ui, []), [], arrow(i64, [], adt($Ui, []))).
$ui.with_h(Mk(W, _, N, M, Sel, Msg), H) := con($Ui, [], 'Mk', [W, H, N, M, Sel, Msg]).
def $ui.with_name :: arrow(adt($Ui, []), [], arrow(str, [], adt($Ui, []))).
$ui.with_name(Mk(W, H, _, M, Sel, Msg), N) := con($Ui, [], 'Mk', [W, H, N, M, Sel, Msg]).
def $ui.with_mode :: arrow(adt($Ui, []), [], arrow(adt(type:ColorMode, []), [], adt($Ui, []))).
$ui.with_mode(Mk(W, H, N, _, Sel, Msg), M) := con($Ui, [], 'Mk', [W, H, N, M, Sel, Msg]).
def $ui.with_selected :: arrow(adt($Ui, []), [], arrow(u32, [], adt($Ui, []))).
$ui.with_selected(Mk(W, H, N, M, _, Msg), Sel) := con($Ui, [], 'Mk', [W, H, N, M, Sel, Msg]).
def $ui.with_message :: arrow(adt($Ui, []), [], arrow(str, [], adt($Ui, []))).
$ui.with_message(Mk(W, H, N, M, Sel, _), Msg) := con($Ui, [], 'Mk', [W, H, N, M, Sel, Msg]).

def $doc.sprites :: arrow(adt($Doc, []), [], array(adt($Sprite, []))).
$doc.sprites(Mk(Ss, _, _)) := Ss.
def $doc.counters :: arrow(adt($Doc, []), [], array(adt($Counter, []))).
$doc.counters(Mk(_, C, _)) := C.
def $doc.with_sprites :: arrow(adt($Doc, []), [], arrow(array(adt($Sprite, [])), [], adt($Doc, []))).
$doc.with_sprites(Mk(_, C, D), Ss) := con($Doc, [], 'Mk', [Ss, C, D]).
def $doc.with_counters :: arrow(adt($Doc, []), [], arrow(array(adt($Counter, [])), [], adt($Doc, []))).
$doc.with_counters(Mk(Ss, _, D), C) := con($Doc, [], 'Mk', [Ss, C, D]).
def $doc.with_dirty :: arrow(adt($Doc, []), [], arrow(bool, [], adt($Doc, []))).
$doc.with_dirty(Mk(Ss, C, _), D) := con($Doc, [], 'Mk', [Ss, C, D]).

def $ses.timers :: arrow(adt($Session, []), [], array(adt($Timer, []))).
$ses.timers(Mk(T, _, _, _, _)) := T.
def $ses.flights :: arrow(adt($Session, []), [], array(adt($Flight, []))).
$ses.flights(Mk(_, F, _, _, _)) := F.
def $ses.armed :: arrow(adt($Session, []), [], adt(eid.Option, [u64])).
$ses.armed(Mk(_, _, A, _, _)) := A.
def $ses.next_effect :: arrow(adt($Session, []), [], u64).
$ses.next_effect(Mk(_, _, _, N, _)) := N.
def $ses.with_timers :: arrow(adt($Session, []), [], arrow(array(adt($Timer, [])), [], adt($Session, []))).
$ses.with_timers(Mk(_, F, A, N, Q), T) := con($Session, [], 'Mk', [T, F, A, N, Q]).
def $ses.with_flights :: arrow(adt($Session, []), [], arrow(array(adt($Flight, [])), [], adt($Session, []))).
$ses.with_flights(Mk(T, _, A, N, Q), F) := con($Session, [], 'Mk', [T, F, A, N, Q]).
def $ses.with_armed :: arrow(adt($Session, []), [], arrow(adt(eid.Option, [u64]), [], adt($Session, []))).
$ses.with_armed(Mk(T, F, _, N, Q), A) := con($Session, [], 'Mk', [T, F, A, N, Q]).
def $ses.with_next_effect :: arrow(adt($Session, []), [], arrow(u64, [], adt($Session, []))).
$ses.with_next_effect(Mk(T, F, A, _, Q), N) := con($Session, [], 'Mk', [T, F, A, N, Q]).
def $ses.with_quit :: arrow(adt($Session, []), [], arrow(bool, [], adt($Session, []))).
$ses.with_quit(Mk(T, F, A, N, _), Q) := con($Session, [], 'Mk', [T, F, A, N, Q]).

def $app.init :: adt($AppState, []).
$app.init :=
    con($AppState, [], 'Mk',
        [con($Ui, [], 'Mk',
             [lit(i64(64)), lit(i64(64)), lit(str("untitled")),
              con(type:ColorMode, [], 'Rgba', []), lit(u32(0)), lit(str("Ready to create a sprite"))]),
         con($Doc, [], 'Mk', [prim(arrEmpty(adt($Sprite, [])), []), prim(arrEmpty(adt($Counter, [])), []), lit(bool(false))]),
         con($Session, [], 'Mk',
             [prim(arrEmpty(adt($Timer, [])), []), prim(arrEmpty(adt($Flight, [])), []),
              con(eid.Option, [u64], 'None', []), lit(u64(1)), lit(bool(false))])]).


def $counter.next :: arrow(array(adt($Counter, [])), [], arrow(u64, [], u64)).
$counter.next(Cs, R) :=
    prim(arrFold(adt($Counter, []), u64),
         [Cs, lit(u64(0)),
          fn(_, Acc, u64, [], arrow(adt($Counter, []), [], u64),
             fn(_, C, adt($Counter, []), [], u64,
                case(C, [[Rep, Nx] => ( prim(iCmp(eq, u64), [Rep, R]) -> Nx ; Acc )])))]).

def $counter.advance :: arrow(array(adt($Counter, [])), [], arrow(u64, [], arrow(u64, [], array(adt($Counter, []))))).
$counter.advance(Cs, R, N) :=
    New is con($Counter, [], 'Mk', [R, prim(iBin(add, u64), [app(ref($counter.next), Cs, R), N])]),
    Kept is prim(arrFold(adt($Counter, []), array(adt($Counter, []))),
                 [Cs, prim(arrEmpty(adt($Counter, [])), []),
                  fn(_, Acc, array(adt($Counter, [])), [], arrow(adt($Counter, []), [], array(adt($Counter, []))),
                     fn(_, C, adt($Counter, []), [], array(adt($Counter, [])),
                        case(C, [[Rep, _] => ( prim(iCmp(eq, u64), [Rep, R]) -> Acc
                                               ; prim(arrPush(adt($Counter, [])), [Acc, C]) )])))]),
    prim(arrPush(adt($Counter, [])), [Kept, New]).

def $name.has_control :: arrow(str, [], arrow(int, [], bool)).
$name.has_control(S, I) :=
    ( prim(intLe, [prim(strByteLen, [S]), I]) -> lit(bool(false))
    ; C is prim(strByteAt, [S, I]),
      ( prim(boolOr, [prim(iCmp(le, u8), [C, lit(u8(31))]), prim(iCmp(eq, u8), [C, lit(u8(127))])])
        -> lit(bool(true))
        ;  app(ref($name.has_control), S, prim(intAdd, [I, lit(int(1))])) ) ).

def $name.ok :: arrow(str, [], bool).
$name.ok(S) :=
    N is prim(strByteLen, [S]),
    ( prim(intLt, [N, lit(int(1))]) -> lit(bool(false))
    ; prim(intLt, [lit(int(128)), N]) -> lit(bool(false))
    ; prim(boolNot, [app(ref($name.has_control), S, lit(int(0)))]) ).

def $ids.exhausted :: arrow(u64, [], bool).
$ids.exhausted(Next) :=
    prim(intLe, [lit(int(18446744073709551615)), prim(intAdd, [prim(u64ToInt, [Next]), lit(int(2))])]).

def $timers.has :: arrow(array(adt($Timer, [])), [], arrow(str, [], bool)).
$timers.has(Ts, Name) :=
    prim(arrFold(adt($Timer, []), bool),
         [Ts, lit(bool(false)),
          fn(_, Acc, bool, [], arrow(adt($Timer, []), [], bool),
             fn(_, T, adt($Timer, []), [], bool,
                case(T, [[N, _] => prim(boolOr, [Acc, prim(strEq, [N, Name])])])))]).

def $timers.arm_autosave :: arrow(array(adt($Timer, [])), [], arrow(u64, [], array(adt($Timer, [])))).
$timers.arm_autosave(Ts, Now) :=
    ( app(ref($timers.has), Ts, lit(str("autosave"))) -> Ts
    ; prim(arrPush(adt($Timer, [])),
           [Ts, con($Timer, [], 'Mk', [lit(str("autosave")), prim(iBin(add, u64), [Now, lit(u64(5000))])])]) ).

def $timers.any_due :: arrow(array(adt($Timer, [])), [], arrow(u64, [], bool)).
$timers.any_due(Ts, Now) :=
    prim(arrFold(adt($Timer, []), bool),
         [Ts, lit(bool(false)),
          fn(_, Acc, bool, [], arrow(adt($Timer, []), [], bool),
             fn(_, T, adt($Timer, []), [], bool,
                case(T, [[_, Due] => prim(boolOr, [Acc, prim(iCmp(le, u64), [Due, Now])])])))]).

def $timers.drop_due :: arrow(array(adt($Timer, [])), [], arrow(u64, [], array(adt($Timer, [])))).
$timers.drop_due(Ts, Now) :=
    prim(arrFold(adt($Timer, []), array(adt($Timer, []))),
         [Ts, prim(arrEmpty(adt($Timer, [])), []),
          fn(_, Acc, array(adt($Timer, [])), [], arrow(adt($Timer, []), [], array(adt($Timer, []))),
             fn(_, T, adt($Timer, []), [], array(adt($Timer, [])),
                case(T, [[_, Due] => ( prim(iCmp(le, u64), [Due, Now]) -> Acc
                                       ; prim(arrPush(adt($Timer, [])), [Acc, T]) )])))]).

def $timers.earliest :: arrow(array(adt($Timer, [])), [], adt(eid.Option, [u64])).
$timers.earliest(Ts) :=
    prim(arrFold(adt($Timer, []), adt(eid.Option, [u64])),
         [Ts, con(eid.Option, [u64], 'None', []),
          fn(_, Acc, adt(eid.Option, [u64]), [], arrow(adt($Timer, []), [], adt(eid.Option, [u64])),
             fn(_, T, adt($Timer, []), [], adt(eid.Option, [u64]),
                case(T, [[_, Due] =>
                   case(Acc, [[] => con(eid.Option, [u64], 'Some', [Due]),
                              [Old] => ( prim(iCmp(lt, u64), [Due, Old])
                                         -> con(eid.Option, [u64], 'Some', [Due])
                                         ;  Acc )])])))]).

def $flights.without :: arrow(array(adt($Flight, [])), [], arrow(u64, [], array(adt($Flight, [])))).
$flights.without(Fs, Id) :=
    prim(arrFold(adt($Flight, []), array(adt($Flight, []))),
         [Fs, prim(arrEmpty(adt($Flight, [])), []),
          fn(_, Acc, array(adt($Flight, [])), [], arrow(adt($Flight, []), [], array(adt($Flight, []))),
             fn(_, F, adt($Flight, []), [], array(adt($Flight, [])),
                case(F, [[I, _] => ( prim(iCmp(eq, u64), [I, Id]) -> Acc
                                     ; prim(arrPush(adt($Flight, [])), [Acc, F]) )])))]).

def $opt.eq :: arrow(adt(eid.Option, [u64]), [], arrow(adt(eid.Option, [u64]), [], bool)).
$opt.eq(None(), None()) := lit(bool(true)).
$opt.eq(None(), Some(_)) := lit(bool(false)).
$opt.eq(Some(_), None()) := lit(bool(false)).
$opt.eq(Some(A), Some(B)) := prim(iCmp(eq, u64), [A, B]).

def $transition.wake :: arrow(adt($Out, []), [], adt($Out, [])).
$transition.wake(Mk(S, Cs)) :=
    Ses is app(ref($st.session), S),
    E is app(ref($timers.earliest), app(ref($ses.timers), Ses)),
    ( app(ref($opt.eq), E, app(ref($ses.armed), Ses))
      -> con($Out, [], 'Mk', [S, Cs])
      ;  con($Out, [], 'Mk',
             [app(ref($st.with_session), S, app(ref($ses.with_armed), Ses, E)),
              prim(arrPush(adt($Command, [])),
                   [Cs, case(E, [[] => con($Command, [], 'TimerCancel', []),
                                 [T] => con($Command, [], 'TimerWakeAt', [T])])])]) ).

def $mode.next :: arrow(adt(type:ColorMode, []), [], adt(type:ColorMode, [])).
$mode.next(Rgba()) := con(type:ColorMode, [], 'Grayscale', []).
$mode.next(Grayscale()) :=
    con(type:ColorMode, [], 'Indexed', [con(type:PaletteIndex, [], 'Mk', [lit(u8(0))])]).
$mode.next(Indexed(_)) := con(type:ColorMode, [], 'Rgba', []).

def $app.reject :: arrow(adt($AppState, []), [], arrow(str, [], adt($Out, []))).
$app.reject(S, Code) :=
    Msg is prim(strAppend, [lit(str("Refused: ")), Code]),
    app(ref($out.push),
        app(ref($out.of), app(ref($st.with_ui), S, app(ref($ui.with_message), app(ref($st.ui), S), Msg))),
        con($Command, [], 'LogWrite', [Msg])).

def $app.accept :: arrow(adt($AppState, []), [], arrow(u64, [], arrow(u64, [], adt($Out, [])))).
$app.accept(S, Now, Next) :=
    Ui is app(ref($st.ui), S),
    Doc is app(ref($st.doc), S),
    Ses is app(ref($st.session), S),
    Name is app(ref($ui.name), Ui),
    Mode is app(ref($ui.mode), Ui),
    W is prim(iToInt(i64), [app(ref($ui.w), Ui)]),
    H is prim(iToInt(i64), [app(ref($ui.h), Ui)]),
    Eff is app(ref($ses.next_effect), Ses),
    Sprite is con($Sprite, [], 'Mk',
        [Next, prim(iBin(add, u64), [Next, lit(u64(1))]), prim(iBin(add, u64), [Next, lit(u64(2))]),
         Name, W, H, Mode, app(ref($palette.default), Mode)]),
    Msg is prim(strAppend,
        [prim(strAppend, [prim(strAppend, [prim(strAppend, [lit(str("Created sprite ")), Name]), lit(str(": "))]),
                          prim(strAppend, [prim(strOfInt, [W]), lit(str(" x "))])]),
         prim(strOfInt, [H])]),
    Doc2 is app(ref($doc.with_dirty),
                app(ref($doc.with_counters),
                    app(ref($doc.with_sprites), Doc,
                        prim(arrPush(adt($Sprite, [])), [app(ref($doc.sprites), Doc), Sprite])),
                    app(ref($counter.advance), app(ref($doc.counters), Doc), lit(u64(1)), lit(u64(3)))),
                lit(bool(true))),
    Ses2 is app(ref($ses.with_next_effect),
                app(ref($ses.with_flights),
                    app(ref($ses.with_timers), Ses, app(ref($timers.arm_autosave), app(ref($ses.timers), Ses), Now)),
                    prim(arrPush(adt($Flight, [])),
                         [app(ref($ses.flights), Ses), con($Flight, [], 'Mk', [Eff, con($EffKind, [], 'Store', [])])])),
                prim(iBin(add, u64), [Eff, lit(u64(1))])),
    S2 is app(ref($st.with_session),
              app(ref($st.with_doc), app(ref($st.with_ui), S, app(ref($ui.with_message), Ui, Msg)), Doc2), Ses2),
    O0 is app(ref($out.of), S2),
    O1 is app(ref($out.push), O0,
              con($Command, [], 'StoreAppend',
                  [Eff, prim(strAppend, [lit(str("history_append sprite.create ")), prim(strOfInt, [prim(u64ToInt, [Next])])])])),
    O2 is app(ref($out.push), O1, con($Command, [], 'LogWrite', [Msg])),
    app(ref($out.push), O2,
        con($Command, [], 'WindowSetTitle', [prim(strAppend, [Name, lit(str(" - Eidovra"))])])).

def $app.create :: arrow(adt($AppState, []), [], arrow(u64, [], adt($Out, []))).
$app.create(S, Now) :=
    Ui is app(ref($st.ui), S),
    Next is app(ref($counter.next), app(ref($doc.counters), app(ref($st.doc), S)), lit(u64(1))),
    case(app(ref(cmd:sprite.create), prim(iToInt(i64), [app(ref($ui.w), Ui)]), prim(iToInt(i64), [app(ref($ui.h), Ui)])),
         [[_] => ( prim(boolNot, [app(ref($name.ok), app(ref($ui.name), Ui))])
                   -> app(ref($app.reject), S, lit(str("sprite.invalid_name")))
                   ;  app(ref($ids.exhausted), Next)
                   -> app(ref($app.reject), S, lit(str("validate.id_exhausted")))
                   ;  app(ref($app.accept), S, Now, Next) ),
          [Code] => app(ref($app.reject), S, Code)]).

def $app.tick :: arrow(adt($AppState, []), [], arrow(u64, [], adt($Out, []))).
$app.tick(S, Now) :=
    Ses is app(ref($st.session), S),
    ( prim(boolNot, [app(ref($timers.any_due), app(ref($ses.timers), Ses), Now)])
      -> app(ref($out.of), S)
      ;  Eff is app(ref($ses.next_effect), Ses),
         Ses2 is app(ref($ses.with_next_effect),
                     app(ref($ses.with_flights),
                         app(ref($ses.with_timers), Ses, app(ref($timers.drop_due), app(ref($ses.timers), Ses), Now)),
                         prim(arrPush(adt($Flight, [])),
                              [app(ref($ses.flights), Ses), con($Flight, [], 'Mk', [Eff, con($EffKind, [], 'Store', [])])])),
                     prim(iBin(add, u64), [Eff, lit(u64(1))])),
         app(ref($out.push), app(ref($out.of), app(ref($st.with_session), S, Ses2)),
             con($Command, [], 'StoreAppend', [Eff, lit(str("autosave"))])) ).

def $app.on_event :: arrow(adt($AppState, []), [], arrow(u64, [], arrow(adt($Event, []), [], adt($Out, [])))).
$app.on_event(S, Now, Click(Id)) :=
    ( prim(iCmp(eq, u32), [Id, lit(u32(5))])
      -> app(ref($out.of),
             app(ref($st.with_ui), S,
                 app(ref($ui.with_mode), app(ref($st.ui), S), app(ref($mode.next), app(ref($ui.mode), app(ref($st.ui), S))))))
      ;  prim(iCmp(eq, u32), [Id, lit(u32(6))])
      -> app(ref($app.create), S, Now)
      ;  app(ref($out.of), S) ).
$app.on_event(S, _, NumberChanged(Id, V)) :=
    ( prim(iCmp(eq, u32), [Id, lit(u32(1))])
      -> app(ref($out.of), app(ref($st.with_ui), S, app(ref($ui.with_w), app(ref($st.ui), S), V)))
      ;  prim(iCmp(eq, u32), [Id, lit(u32(2))])
      -> app(ref($out.of), app(ref($st.with_ui), S, app(ref($ui.with_h), app(ref($st.ui), S), V)))
      ;  app(ref($out.of), S) ).
$app.on_event(S, _, TextChanged(Id, T)) :=
    ( prim(iCmp(eq, u32), [Id, lit(u32(3))])
      -> app(ref($out.of), app(ref($st.with_ui), S, app(ref($ui.with_name), app(ref($st.ui), S), T)))
      ;  app(ref($out.of), S) ).
$app.on_event(S, Now, MenuPick(Id)) :=
    ( prim(iCmp(eq, u32), [Id, lit(u32(10))])
      -> app(ref($app.create), S, Now)
      ;  prim(iCmp(eq, u32), [Id, lit(u32(11))])
      -> app(ref($out.push),
             app(ref($out.of), app(ref($st.with_session), S, app(ref($ses.with_quit), app(ref($st.session), S), lit(bool(true))))),
             con($Command, [], 'WindowClose', []))
      ;  app(ref($out.of), S) ).
$app.on_event(S, _, CanvasPointer(Id, X, Y, Down)) :=
    I is prim(iBin(add, u32), [prim(iBin(mul, u32), [Y, lit(u32(8))]), X]),
    ( prim(boolAnd, [prim(iCmp(eq, u32), [Id, lit(u32(4))]), Down])
      -> ( prim(intLt, [prim(iToInt(u32), [I]),
                        prim(arrLen(adt(type:PaletteEntry, [])), [app(ref($pal.entries), app(ref($app.palette), S))])])
           -> app(ref($out.of), app(ref($st.with_ui), S, app(ref($ui.with_selected), app(ref($st.ui), S), I)))
           ;  app(ref($out.of), S) )
      ;  app(ref($out.of), S) ).
$app.on_event(S, Now, Tick()) := app(ref($app.tick), S, Now).
$app.on_event(S, _, StoreDone(Id)) :=
    Ses is app(ref($st.session), S),
    app(ref($out.of),
        app(ref($st.with_session), S,
            app(ref($ses.with_flights), Ses, app(ref($flights.without), app(ref($ses.flights), Ses), Id)))).

def $app.step :: arrow(adt($AppState, []), [], arrow(u64, [], arrow(adt($Event, []), [], adt($Out, [])))).
$app.step(S, Now, E) := app(ref($transition.wake), app(ref($app.on_event), S, Now, E)).

note $counter.next :: doc("stand-in for map.get_or(id_counters(project(State)), Replica, 0): the counters are an array of (replica, next) pairs until the language has maps (WG-6706)").
note $counter.advance :: doc("stand-in for alloc.advance over the id_counters map (WG-6706)").
note $timers.arm_autosave :: doc("stand-in for cmd:app.timer_set on the timers map, key autosave (WG-6706); the interval is AUTOSAVE_INTERVAL_MIN_MS = 5000 of persistence/autosave-recovery.md section 2, not the 60000 default, so a wake is observable in a short run").
note $timers.earliest :: doc("transition.wake: array.min over the timer due times; the timers are an array of (name, due) pairs until maps exist (WG-6706)").
note $flights.without :: doc("stand-in for removing an entry of the effects_in_flight map when the host reports completion (WG-6706)").
note $transition.wake :: doc("transition.wake of architecture/transition.md section 2.3: a Timer WakeAt or Cancel effect exactly when armed_wake changes").
note $status.saving :: doc("saving(State) of panel-registry.md: an effect of kind Store is in flight").
note $app.create :: doc("cmd:sprite.create decision table rows 2, 3, 6 and 7 (sprite.md section 1): size through cmd:sprite.create, name, id exhaustion, then the created state; rows 1, 4 and 5 (document, pixel ratio, background) need payload fields the slice does not carry").
note $app.step :: doc("step(State, now, Event) -> (State, Commands): now is an explicit input; no definition reads a clock").
note $app.step :: assumes(["the host supplies now in milliseconds on every step and delivers Tick when an armed wake is due and StoreDone when a store.append completes"]).

