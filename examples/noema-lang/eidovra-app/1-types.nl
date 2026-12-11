module eid.impl.

type $Counter :: Mk(replica: u64, next: u64).
type $Timer :: Mk(name: str, due: u64).
type $EffKind :: Store() | Wake().
type $Flight :: Mk(id: u64, kind: adt($EffKind, [])).
type $Sprite :: Mk(id: u64, frame: u64, layer: u64, name: str, w: int, h: int,
                   mode: adt(type:ColorMode, []), palette: adt(type:Palette, [])).
type $Ui :: Mk(w: i64, h: i64, name: str, mode: adt(type:ColorMode, []), selected: u32, message: str).
type $Doc :: Mk(sprites: array(adt($Sprite, [])), counters: array(adt($Counter, [])), dirty: bool).
type $Session :: Mk(timers: array(adt($Timer, [])), flights: array(adt($Flight, [])),
                    armed: adt(eid.Option, [u64]), next_effect: u64, quit: bool).
type $AppState :: Mk(ui: adt($Ui, []), doc: adt($Doc, []), session: adt($Session, [])).

type $Command :: WindowSetTitle(str) | ClipboardWrite(str) | LogWrite(str) | StorageWrite(str, str)
               | StoreAppend(u64, str) | TimerWakeAt(u64) | TimerCancel() | WindowClose().
type $Event :: Click(u32) | NumberChanged(u32, i64) | TextChanged(u32, str) | MenuPick(u32)
             | CanvasPointer(u32, u32, u32, bool) | Tick() | StoreDone(u64).
type $Out :: Mk(state: adt($AppState, []), commands: array(adt($Command, []))).

type $Label :: Mk(first: u8, rest: str).
type $Widget :: Text(str) | Button(u32, adt($Label, []), str) | Number(u32, adt($Label, []), i64, i64, i64)
              | Field(u32, adt($Label, []), str) | Canvas(u32, adt($Label, []), u32, u32, array(u32))
              | Row(array(adt($Widget, []))) | Column(array(adt($Widget, []))).
type $MenuItem :: Mk(id: u32, label: adt($Label, []), enabled: bool).
type $Menu :: Mk(title: adt($Label, []), items: array(adt($MenuItem, []))).
type $Dock :: Leaf(adt($Label, []), adt($Widget, [])) | Split(u8, u32, adt($Dock, []), adt($Dock, []))
            | Tabs(array(adt($Dock, [])), u32).
type $View :: Mk(menus: array(adt($Menu, [])), dock: adt($Dock, []), status: str).
