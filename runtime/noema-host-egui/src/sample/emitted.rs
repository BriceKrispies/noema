#![forbid(unsafe_code)]
#![allow(non_snake_case, non_camel_case_types, non_upper_case_globals, unused_mut, unused_assignments, unused_variables, unused_parens, unused_braces, unreachable_code, unreachable_patterns, dead_code, clippy::all)]
use std::sync::Arc;
#[inline(always)]
fn __nm_ix(i: u64) -> usize { usize::try_from(i).unwrap_or(usize::MAX) }
#[cold]
#[inline(never)]
fn __nm_trap() -> ! { panic!("trap") }

#[derive(Clone)]
pub struct Label {
pub first: u8,
pub rest: Arc<Vec<u8>>,
}

#[derive(Clone)]
pub enum __nm_Widget {
Text(Arc<Vec<u8>>),
Button(u32, Label, Arc<Vec<u8>>),
Number(u32, Label, i64, i64, i64),
Field(u32, Label, Arc<Vec<u8>>),
Canvas(u32, Label, u32, u32, Arc<Vec<u32>>),
Row(Arc<Vec<Widget>>),
Column(Arc<Vec<Widget>>),
}
#[derive(Clone)]
pub struct Widget { pub v: Arc<__nm_Widget> }

#[derive(Clone)]
pub struct MenuItem {
pub id: u32,
pub label: Label,
pub enabled: u8,
}

#[derive(Clone)]
pub struct Menu {
pub title: Label,
pub items: Arc<Vec<MenuItem>>,
}

#[derive(Clone)]
pub enum __nm_Dock {
Leaf(Label, Widget),
Split(u8, u32, Dock, Dock),
Tabs(Arc<Vec<Dock>>, u32),
}
#[derive(Clone)]
pub struct Dock { pub v: Arc<__nm_Dock> }

#[derive(Clone)]
pub struct View {
pub menus: Arc<Vec<Menu>>,
pub dock: Dock,
pub status: Arc<Vec<u8>>,
}

#[derive(Clone)]
pub enum __nm_Event {
Click(u32),
NumberChanged(u32, i64),
TextChanged(u32, Arc<Vec<u8>>),
MenuPick(u32),
CanvasPointer(u32, u32, u32, u8),
Tick,
StoreDone(u64),
}
#[derive(Clone)]
pub struct Event { pub v: Arc<__nm_Event> }

#[derive(Clone)]
pub enum __nm_Command {
WindowSetTitle(Arc<Vec<u8>>),
ClipboardWrite(Arc<Vec<u8>>),
LogWrite(Arc<Vec<u8>>),
StorageWrite(Arc<Vec<u8>>, Arc<Vec<u8>>),
StoreAppend(u64, Arc<Vec<u8>>),
TimerWakeAt(u64),
TimerCancel,
WindowClose,
}
#[derive(Clone)]
pub struct Command { pub v: Arc<__nm_Command> }

#[derive(Clone)]
pub struct State {
pub n: i64,
pub name: Arc<Vec<u8>>,
pub pixels: Arc<Vec<u32>>,
}

#[derive(Clone)]
pub struct StepResult {
pub state: State,
pub commands: Arc<Vec<Command>>,
}

pub fn init() -> State {
return State { n: (0u64 as i64), name: Arc::new(vec![117u8, 110u8, 116u8, 105u8, 116u8, 108u8, 101u8, 100u8]), pixels: Arc::new(vec![0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32, 0u32]) };
}

pub fn step(mut s: State, mut e: Event) -> StepResult {
let mut id: u32 = 0u32;
let mut num: i64 = 0i64;
let mut t: Arc<Vec<u8>> = Arc::new(Vec::new());
let mut x: u32 = 0u32;
let mut y: u32 = 0u32;
let mut down: u8 = 0u8;
{ let __nm_s = e.clone();
match &*__nm_s.v {
__nm_Event::Click(__f0) => {
id = __f0.clone();
if ((((id) == (1u32)) as u8)) != 0 {
return StepResult { state: State { n: (s.n.clone()).wrapping_add((1u64 as i64)), name: s.name.clone(), pixels: s.pixels.clone() }, commands: Arc::new(vec![Command { v: Arc::new(__nm_Command::LogWrite(Arc::new(vec![105u8, 110u8, 99u8, 114u8, 101u8, 109u8, 101u8, 110u8, 116u8, 101u8, 100u8]))) }]) };
} else {
}
}
__nm_Event::NumberChanged(__f0, __f1) => {
id = __f0.clone();
num = __f1.clone();
if ((((id) == (2u32)) as u8)) != 0 {
return StepResult { state: State { n: num, name: s.name.clone(), pixels: s.pixels.clone() }, commands: Arc::new(Vec::<Command>::new()) };
} else {
}
}
__nm_Event::TextChanged(__f0, __f1) => {
id = __f0.clone();
t = __f1.clone();
if ((((id) == (3u32)) as u8)) != 0 {
return StepResult { state: State { n: s.n.clone(), name: t.clone(), pixels: s.pixels.clone() }, commands: Arc::new(vec![Command { v: Arc::new(__nm_Command::WindowSetTitle(t.clone())) }]) };
} else {
}
}
__nm_Event::MenuPick(__f0) => {
id = __f0.clone();
if ((((id) == (10u32)) as u8)) != 0 {
return StepResult { state: init(), commands: Arc::new(vec![Command { v: Arc::new(__nm_Command::LogWrite(Arc::new(vec![114u8, 101u8, 115u8, 101u8, 116u8]))) }]) };
} else {
}
if ((((id) == (11u32)) as u8)) != 0 {
return StepResult { state: s.clone(), commands: Arc::new(vec![Command { v: Arc::new(__nm_Command::ClipboardWrite(s.name.clone())) }]) };
} else {
}
if ((((id) == (12u32)) as u8)) != 0 {
return StepResult { state: s.clone(), commands: Arc::new(vec![Command { v: Arc::new(__nm_Command::StorageWrite(Arc::new(vec![110u8, 97u8, 109u8, 101u8]), s.name.clone())) }]) };
} else {
}
}
__nm_Event::CanvasPointer(__f0, __f1, __f2, __f3) => {
id = __f0.clone();
x = __f1.clone();
y = __f2.clone();
down = __f3.clone();
if ((((down) != (0u8)) as u8)) != 0 {
if ((((x) < (8u32)) as u8)) != 0 {
if ((((y) < (8u32)) as u8)) != 0 {
return StepResult { state: State { n: s.n.clone(), name: s.name.clone(), pixels: { let mut __t = s.pixels.clone(); let __i = __nm_ix(((((y).wrapping_mul(8u32)).wrapping_add(x)) as u64)); let __v = 4278255360u32; Arc::make_mut(&mut __t)[__i] = __v; __t } }, commands: Arc::new(Vec::<Command>::new()) };
} else {
}
} else {
}
} else {
}
}
_ => {
}
}
}
return StepResult { state: s.clone(), commands: Arc::new(Vec::<Command>::new()) };
}

pub fn view(mut s: State) -> View {
return View { menus: Arc::new(vec![Menu { title: Label { first: 70u8, rest: Arc::new(vec![105u8, 108u8, 101u8]) }, items: Arc::new(vec![MenuItem { id: 10u32, label: Label { first: 82u8, rest: Arc::new(vec![101u8, 115u8, 101u8, 116u8]) }, enabled: 1u8 }, MenuItem { id: 11u32, label: Label { first: 67u8, rest: Arc::new(vec![111u8, 112u8, 121u8, 32u8, 110u8, 97u8, 109u8, 101u8]) }, enabled: 1u8 }, MenuItem { id: 12u32, label: Label { first: 83u8, rest: Arc::new(vec![97u8, 118u8, 101u8, 32u8, 110u8, 97u8, 109u8, 101u8]) }, enabled: 1u8 }]) }]), dock: Dock { v: Arc::new(__nm_Dock::Split(0u8, 300u32, Dock { v: Arc::new(__nm_Dock::Leaf(Label { first: 67u8, rest: Arc::new(vec![111u8, 110u8, 116u8, 114u8, 111u8, 108u8, 115u8]) }, Widget { v: Arc::new(__nm_Widget::Column(Arc::new(vec![Widget { v: Arc::new(__nm_Widget::Text(Arc::new(vec![67u8, 111u8, 117u8, 110u8, 116u8, 101u8, 114u8]))) }, Widget { v: Arc::new(__nm_Widget::Button(1u32, Label { first: 73u8, rest: Arc::new(vec![110u8, 99u8, 114u8, 101u8, 109u8, 101u8, 110u8, 116u8]) }, Arc::new(vec![73u8, 110u8, 99u8, 114u8, 101u8, 109u8, 101u8, 110u8, 116u8]))) }, Widget { v: Arc::new(__nm_Widget::Number(2u32, Label { first: 67u8, rest: Arc::new(vec![111u8, 117u8, 110u8, 116u8, 101u8, 114u8, 32u8, 118u8, 97u8, 108u8, 117u8, 101u8]) }, s.n.clone(), ((0u64 as i64)).wrapping_sub((1000u64 as i64)), (1000u64 as i64))) }, Widget { v: Arc::new(__nm_Widget::Field(3u32, Label { first: 78u8, rest: Arc::new(vec![97u8, 109u8, 101u8]) }, s.name.clone())) }]))) })) }, Dock { v: Arc::new(__nm_Dock::Leaf(Label { first: 67u8, rest: Arc::new(vec![97u8, 110u8, 118u8, 97u8, 115u8]) }, Widget { v: Arc::new(__nm_Widget::Canvas(4u32, Label { first: 68u8, rest: Arc::new(vec![114u8, 97u8, 119u8, 105u8, 110u8, 103u8, 32u8, 99u8, 97u8, 110u8, 118u8, 97u8, 115u8]) }, 8u32, 8u32, s.pixels.clone())) })) })) }, status: s.name.clone() };
}

