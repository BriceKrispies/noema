#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
use nm_rt::*;
pub use nm_std::*;
pub use nm_ui::*;

fn nm_export_init__nm_init() -> Tui_demo_State {
return k_ui_demo_init_fb104201();
}

pub fn nm_export_init() -> Tui_demo_State {
thread_local! { static __NM_C: Tui_demo_State = nm_export_init__nm_init(); }
__NM_C.with(|c| c.clone())
}

pub fn nm_export_step(mut a0: Tui_demo_State, mut a1: u64, mut a2: Tstd_app_Event) -> Tui_demo_Out {
let mut t_0: Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>> = (Arc::new(|_p0: u64| -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> { __nm_trap() }) as Arc<dyn Fn(u64) -> Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>>);
let mut t_1: Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out> = (Arc::new(|_p0: Tstd_app_Event| -> Tui_demo_Out { __nm_trap() }) as Arc<dyn Fn(Tstd_app_Event) -> Tui_demo_Out>);
t_0 = k_ui_demo_step_39e7000f(a0.clone());
t_1 = (&*(t_0.clone()))(a1);
return (&*(t_1.clone()))(a2.clone());
}

pub fn nm_export_view(mut a0: Tui_demo_State, mut a1: i32, mut a2: i32) -> Tstd_ui_Frame {
let mut t_0: Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>> = (Arc::new(|_p0: i32| -> Arc<dyn Fn(i32) -> Tstd_ui_Frame> { __nm_trap() }) as Arc<dyn Fn(i32) -> Arc<dyn Fn(i32) -> Tstd_ui_Frame>>);
let mut t_1: Arc<dyn Fn(i32) -> Tstd_ui_Frame> = (Arc::new(|_p0: i32| -> Tstd_ui_Frame { __nm_trap() }) as Arc<dyn Fn(i32) -> Tstd_ui_Frame>);
t_0 = k_ui_demo_view_e51d142d(a0.clone());
t_1 = (&*(t_0.clone()))(a1);
return (&*(t_1.clone()))(a2);
}


/// The application's state: the type of its `init` export.
pub type NmState = Tui_demo_State;
