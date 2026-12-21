#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, unused_imports, clippy::all)]
use std::sync::Arc;
use nm_rt::*;
pub use nm_std::*;
pub use nm_ui::*;

fn nm_export_init__nm_init() -> Tui_demo_State {
return k_ui_demo_init_fb104201();
}

pub fn nm_export_init() -> Tui_demo_State { __NM_KS.with(|k| __nm_kget(&k.nm_export_init, nm_export_init__nm_init)) }

pub fn nm_export_step(mut a0: Tui_demo_State, mut a1: u64, mut a2: Tstd_app_Event) -> Tui_demo_Out {
return k_ui_demo_step_39e7000f_u(a0, a1, a2);
}

pub fn nm_export_view(mut a0: Tui_demo_State, mut a1: i32, mut a2: i32) -> Tstd_ui_Frame {
return k_ui_demo_view_e51d142d_u(a0, a1, a2);
}

struct __nm_Ks {
nm_export_init: std::cell::RefCell<Option<Tui_demo_State>>,
}
thread_local! { static __NM_KS: __nm_Ks = const { __nm_Ks { nm_export_init: std::cell::RefCell::new(None), } }; }


/// The application's state: the type of its `init` export.
pub type NmState = Tui_demo_State;

/// The guards of a root call (WG-6874): the host sets the fuel before each call of the program.
pub use nm_rt::{__nm_guard_begin, __nm_guard_left, __nm_lazy_sweep};
