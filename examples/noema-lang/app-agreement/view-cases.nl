def eid.impl.case.app_init :: arrow(unit, [], adt(eid.type.AppState, [])).
eid.impl.case.app_init(_) := ref(eid.impl.app.init).

def eid.impl.case.app_view_1920x1080 :: arrow(unit, [], adt(std.ui.Frame, [])).
eid.impl.case.app_view_1920x1080(_) := app(ref(eid.impl.app.view), ref(eid.impl.app.init), lit(i32(1920)), lit(i32(1080))).

def eid.impl.case.app_view_1366x768 :: arrow(unit, [], adt(std.ui.Frame, [])).
eid.impl.case.app_view_1366x768(_) := app(ref(eid.impl.app.view), ref(eid.impl.app.init), lit(i32(1366)), lit(i32(768))).

def eid.impl.case.app_view_1280x720 :: arrow(unit, [], adt(std.ui.Frame, [])).
eid.impl.case.app_view_1280x720(_) := app(ref(eid.impl.app.view), ref(eid.impl.app.init), lit(i32(1280)), lit(i32(720))).
