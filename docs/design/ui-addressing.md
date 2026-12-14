# Semantic element addressing in std.ui (WG-6968)

Status: design, not implemented.  Section 12 lists the choices that are hard to reverse; they need the owner's answer
before implementation starts.  Scope: `std.ui` and `std.app` (`Noema/Lib/Stdlib/Ui.lean`), the application emission
(`NoemaTests/AppEmit.lean`, `codegen/Codegen/App.lean`, `codegen/Codegen/HostEgui.lean`) and the egui host
(`runtime/noema-host-egui`).  General for every Noema application.  Eidovra appears only as the example that shows the
problem; nothing in the design names it.

The design is written against `std.ui` as it stands on branch `wg-6874` (the absolute `Node` frame with `Region`,
`Group`, `FaceButton`, `Tab`, `Dropdown` and the other WG-6898 elements, and `Click(id, ClickInfo)` of C15), and against
the content tree `El` of `docs/design/app-runtime.md` section 4.1, which replaces the absolute frame later.  Both get the
same addressing.

Inputs: `docs/design/app-runtime.md` (WG-6874: C14 fit, C15 `ClickInfo`, `Hint`, `Region`, `Keyed`, the view dump);
`docs/design/input-injection.md` (WG-6850: platform traces, the human-input model, intent scripts);
`docs/design/ui-elements.md`; the host's `script.rs` (`dump_view`), `intent.rs`, `trace.rs` and `ui.rs` (`Layout`).

## 1. What is wrong today

Every interactive node carries `id: u32`, chosen by the program.  The id does three jobs at once:

1. **Routing.**  `step` receives `Click(id, info)` and works out what was clicked from the number.
2. **Test targets.**  Intent scripts, input scripts, scenario files and view dumps name widgets by the same number
   (`click ui:34001 ctrl`, `expect selected 107`).
3. **Host identity.**  The host keys its own state (focus, an open dropdown, the pressed button, tooltips, egui's widget
   ids, AccessKit node ids) by it.

Applications build ids by arithmetic on positions.  A layer row is `Region(34000 + R, ..)` with `R` its row on screen,
its eye button `30000 + 2 * R`, a palette swatch `21000 + index`.  That fails each job in a different way:

| Job | Failure |
|---|---|
| test targets | A scenario says `click ui:34001`.  That means "whatever is in the second row", not "the layer named Layer 2".  When the rows are reordered, a layer is added above, or the window is short enough to show fewer rows, the scenario clicks something else and may still pass.  Nothing in the number says what it is; a reader needs the program's id table. |
| host identity | Focus, an open dropdown or a hover kept for id `32001` stays on row 2 when the layer under it moves, so the opened opacity menu now belongs to another layer. |
| routing | Events are queued within a frame.  A key that deletes a layer followed by a click in the same frame delivers `34001` to a state in which row 2 holds a different layer.  The click acts on a layer the person never pointed at. |
| accessibility | A screen reader and the platform's automation API (UI Automation, AT-SPI, NSAccessibility) see egui's hashed ids, so no external tool can name a control. |
| uniqueness | Nothing checks that two nodes do not share an id.  An overlap in id ranges (`30000 + 2 * R` against `30999`) is silent. |

This design gives every node a semantic **address**, derived from names the program gives and from the keys of the
items it lists, and makes the address the only way tests, traces, the view dump and assistive technology identify a
node.  Section 12, Q3, keeps the `u32` for routing in this step and proposes how routing could stop depending on it.

## 2. What is borrowed, and from where

| Source | What it does | What this design takes |
|---|---|---|
| Accessibility trees: AccessKit (`accesskit::Node`: role, label, value, states, `author_id`), WAI-ARIA roles and states | a tree of semantic nodes with a role, an accessible name and state flags, kept apart from drawing | the address tree is the accessibility tree: one walk produces both (section 9) |
| UI Automation `AutomationId` (Windows), the AT-SPI accessible id (Linux), `accessibilityIdentifier` (macOS) | a stable identifier for automation, separate from the localised name | the address is the node's `author_id`, which the AccessKit adapters publish as these three (checked in `accesskit_windows` `node.rs`, `automation_id`; `accesskit_atspi_common` and `accesskit_macos` read the same field) |
| Playwright locators (`getByRole(role, { name })`, chained locators, strict mode) | find an element by role and accessible name; a locator matching more than one element is an error | selectors by role and label, chained by scope; an ambiguous selector is an error, never "the first" (section 6) |
| React and Elm keys (`key` props, `Html.Keyed`) | list children are identified by a key, not their index, so state follows the item across reorders | list items are addressed by key (`layer#12`); host state is keyed by address (section 5) |
| XPath predicates (`step[predicate][position]`) | filters applied in order to the nodes a step selects | the filter syntax of selectors (section 3.3) |
| Flutter `Semantics` widgets and `SemanticsNode.identifier` | semantics are declared in the widget tree, and the identifier is distinct from the label | names are declared in the view, never derived from labels or positions (section 4) |

## 3. The address grammar

### 3.1 Two forms: canonical addresses and selectors

- A **canonical address** identifies one node.  It is a path of names and keys only:
  - `layers/layer#12/visibility`
  - `file/export/png`
  - `canvas`
  The host computes it.  The view dump prints it, the build checks it, AccessKit publishes it, and traces record it.
- A **selector** is a query that a driver resolves to exactly one canonical address in the frame on screen, or fails.
  It may add roles, labels, values, states and positions:
  - `panel:layers/row:layer[label='Layer 2']/toggle:visibility`
  - `menu:file/item:save`
  - `layers/layer[2]`
  Every canonical address is also a selector that matches only itself.

The role is not part of a node's identity.  A selector may name it (`toggle:visibility`), and resolution then checks it.
A button that becomes an icon button keeps its canonical address, and a selector without a role still finds it.

### 3.2 Grammar

```text
canonical := seg { "/" seg }
seg       := name [ "#" key ]
name      := lower { lower | digit | "-" }            1 to 48 characters; lower = a..z
key       := digits                                     a u64 in decimal, no leading zero (KeyNum)
           | "'" { char | "''" } "'"                  a text key (KeyText); a quote is doubled; any other char as is

selector  := sstep { "/" sstep }
sstep     := "**"                                       this node or any descendant (at any depth)
           | [ role ":" ] ( name | "*" ) [ "#" key ] { filter }
role      := one of the role words of section 3.4
filter    := "[" ( position | state | match ) "]"
position  := int | "last"                              1-based among the nodes the step has matched so far
state     := [ "!" ] flag                              flag one of section 7.2's state words
match     := attr op "'" { char | "''" } "'"          attr: label | value;  op: "=" exact, "^=" prefix, "*=" contains
```

- Whitespace is not allowed outside quotes.
- A name never contains `.`, `:`, `#`, `/`, `[` or a quote, so a segment is read without lookahead.
- The `**` step and the filters exist only in selectors.  A canonical address has neither.
- `#` always marks a key, so `layer#12` (an item) and `layer` (a single node named `layer`) cannot be confused.
- A text key is always quoted, so `recent/file#'notes/a.png'` is one segment.

The prototype parser and resolver used to check this grammar (twenty cases: unique, ambiguous, absent, positional,
state, prefix, descendant, quoted keys and seven malformed selectors) is about 120 lines of Python and is not committed.
Section 13 lists what it showed.

### 3.3 Forms of selection

| Form | Example | Stable across | Use |
|---|---|---|---|
| by name | `layers/add`, `file/save` | sizes, themes, layout changes, relabelling, translation | single controls the program names |
| by key | `layers/layer#12/visibility` | all of the above, and reorders, renames and insertions | traces, the host's own state, generated tests |
| by label | `layers/layer[label='Layer 2']` | everything except a change of the label, which is what a person reads | scenarios written in user terms |
| by value or state | `layers/layer[selected]`, `layers/layer[value^='Multiply']` | as by label | "the selected row", "the row in Multiply" |
| by position | `layers/layer[2]`, `layers/layer[last]` | nothing that reorders the list | only for claims about display order ("Shift-click selects a range in display order") |
| by role | `**/toggle:*[label='Hide Body']` | as by label | generators and exploratory drivers |

A selector chooses its own stability.  A scenario that means "the layer the person named Layer 2" selects by label.  It
breaks only if the label changes, which is the user-visible event the scenario is about.

### 3.4 Roles

Roles are a closed vocabulary.  Each one maps to one AccessKit role (section 9) and one input model (section 8.4):

| Role | From | AccessKit role |
|---|---|---|
| `button` | `Button`, `IconButton`, `GlyphButton`, `FaceButton` | `Button` |
| `toggle` | a button whose `At.role` is `Toggle` (section 4.2) | `Button` with `toggled` |
| `radio` | a button whose `At.role` is `Radio` | `RadioButton` |
| `checkbox` | `Checkbox` | `CheckBox` |
| `field` | `Field` | `TextInput` |
| `number`, `spin`, `slider` | `Number`, `Spin`, `Slider` | `SpinButton`, `SpinButton`, `Slider` |
| `dropdown`, `option` | `Dropdown`; its options (host-generated, section 4.4) | `ComboBox`, `ListBoxOption` |
| `tab` | `Tab` | `Tab` |
| `menu`, `item` | `Menu`, `MenuItem.Sub`; `MenuItem.Entry` | `Menu` (`MenuItem` with children), `MenuItem` / `MenuItemCheckBox` |
| `canvas`, `image` | `Surface`, `Canvas`; `Image` | `Canvas`, `Image` |
| `region` | `Region` | `ListItem` when keyed, else `Button` |
| `scope` kinds: `panel`, `list`, `row`, `dialog`, `toolbar`, `group` | `Scope(.., kind, ..)` (section 4.2) | `Pane`, `List`, `ListItem`, `Dialog`, `Toolbar`, `Group` |
| `text` | a named `Text` or `Hint` | `Label` |

## 4. How addresses derive from the view

### 4.1 The rule

A node's canonical address is the address of its nearest **addressed ancestor**, then `/`, then its own segment.  A
node is addressed when it carries an `At` (section 4.2).  Everything else is transparent to addressing:

- `Fill`, `Border`, `Line`, `Panel`, `Icon` and `GlyphIcon`;
- `Clip`, an unnamed `Group` and an unnamed `Text`;
- in the content tree, every layout container (`Row`, `Column`, `Stack`, `Grid`, `Flow`, `Overflow`, `Scroll`,
  `Responsive`, `Absolute`, `Keyed`).

So moving a panel from the left dock to the right, putting a control in a `Row` instead of a `Column`, choosing another
`Responsive` branch or wrapping a subtree in `lazy` changes no address.  Addresses come from **meaning**: panels,
dialogs, lists, items and controls.  They never come from layout.

### 4.2 What the program declares: the public interface change

```text
std.ui.Name  = Mk(text: str)                      built only from a literal (section 5.1); the name grammar of 3.2
std.ui.Key   = NoKey | KeyNum(u64) | KeyText(str)
std.ui.Role  = Auto | Toggle | Radio              how a button behaves, where the constructor does not say
std.ui.At    = Mk(name: Name, key: Key, role: Role, id: u32)
std.ui.Scope = Panel | List | Row | Dialog | Toolbar | GroupScope
```

| Constructor (wg-6874 form) | Change |
|---|---|
| `Button`, `IconButton`, `GlyphButton`, `FaceButton`, `Field`, `Number`, `Canvas`, `Surface`, `Dropdown`, `Checkbox`, `Spin`, `Slider`, `Tab`, `Region` | the first field `id: u32` becomes `at: At`.  The routing id moves into `At.id`, and events carry it as today (Q3). |
| `Image` | `id: u32` becomes `at: At`.  An image is addressable but not interactive. |
| `Group(Rect, Label, array(Node))` | unchanged and transparent |
| new: `Scoped(Rect, at: At, kind: Scope, Label, array(Node))` | a named scope: a panel, a dialog, a list, a non-interactive row.  Draws nothing and sends nothing; its children are drawn. |
| `Text(Rect, Text, h, v)`, `Hint(Rect, Label, tip, help)` | unchanged and transparent.  New `NamedText(Rect, at: At, Text, h, v)` for a text an observer must find by name (a status, a counter). |
| `Menu(title, items, tip, help)` | gains `name: Name` |
| `MenuItem.Entry(id, label, ..)` | `id: u32` becomes `at: At` |
| `MenuItem.Sub(label, items, ..)` | gains `name: Name` |
| `El` (content tree, app-runtime 4.1) | the widget leaves change as above; `Scoped(at, kind, Label, El)` is added.  `Keyed(key, El)` stays for host state of unnamed subtrees. |

`std.app.Event` is unchanged: `Click(id, info)` and the others still carry `At.id`.  The view dump, intents, traces and
AccessKit never show `id` (section 5.4).

For example, a layer row in the absolute frame:

```noema
Region(At(name("layer"), KeyNum(layer_id(Ly)), Auto, 34000 + R), Rect(..), view.label(view.layer_name(Ly)), Picked, true, Tip, Help,
       [ Panel(..),
         FaceButton(At(name("visibility"), NoKey, Toggle, 30000 + 2 * R), Rect(..), EyeLabel, EyeFace, false, visible(Row), .., ..),
         FaceButton(At(name("lock"), NoKey, Toggle, 30001 + 2 * R), Rect(..), LockLabel, LockFace, false, locked(Row), .., ..),
         Dropdown(At(name("opacity"), NoKey, Auto, 32000 + R), ..),
         Dropdown(At(name("blend"), NoKey, Auto, 33000 + R), ..),
         Text(..) ])
```

Inside `Scoped(.., At(name("layers"), NoKey, Auto, 0), Panel, view.label("Layers"), [..])` the eye button's canonical
address is `layers/layer#12/visibility`.  Its label `Hide Layer 2` belongs to the accessibility layer and can change
with state; the address does not.

### 4.3 The row's own controls are its children

A control belongs to an item only if it is a descendant of the item's node.  Many absolute frames list a row's controls
as flat siblings of the row, which gives them addresses outside the item.  Migration moves them into the item's
`Region` or `Scoped` children (section 11).  The rule holds in the content tree for free: a row is one subtree.

### 4.4 Host-generated nodes

The host draws some interactive things that the program does not list as nodes.  Each gets a fixed address under its
owner:

| Host node | Address | Notes |
|---|---|---|
| a `Dropdown`'s options | `<dropdown>/option#<index>` | present while the popup is open; state `hidden` while it is closed (the program lists them) |
| a menu title in the `MenuBar` | the menu's own `name` at the bar's scope | `MENU_TITLE_BASE + index` disappears |
| an `Overflow` container's "more" button | `<container>/more` | the items it holds keep their own addresses, with state `overflowed` |
| a `Scroll`'s bar | none | reached through the wheel; not a target |
| tooltips and the explainer | none | observed as text, not targets |

## 5. Uniqueness, stability and refusals

### 5.1 Build-time refusals (`noema-emit-app`, `--check`)

| Code | Refused when | Why at build time |
|---|---|---|
| `address.name-literal` | a `std.ui.Name` is built from anything but a string literal (a variable, a concatenation, a call) | names are the static vocabulary of the interface, so the set of every name an application can show is readable from its source without running it (the generator of WG-6970 starts there) |
| `address.name-form` | a name literal does not match the grammar of 3.2 | a malformed name could never be selected |
| `address.missing` | an interactive constructor gets an `At` whose name is the empty literal; cannot occur otherwise | the type gives every interactive node a name by construction |
| `address.sibling-duplicate` | two `At`s with the same literal name and `NoKey` are elements of one array literal of nodes (or children of one constructor) | the cases that are visible in the source are refused before anything runs |
| `address.repeat-unkeyed` | an `At` with `NoKey` is built in the body of `array.tabulate`, `array.map` or a fold, and that body does not depend on the element index or value through a `case` | a row built per element must carry a key |

The last two checks are **sound but incomplete**: a duplicate that arises only from values at run time is caught by
5.2.  They walk the same kernel terms as the totality check (app-runtime 7.1) and print the same kind of refusal:

```text
REFUSED (address.name-literal): def app.view.tool_button: name(str.concat("tool-", T)) is not a literal; give each tool its own name, or key one name: At(name("tool"), KeyText(T), ..)
REFUSED (address.repeat-unkeyed): def app.view.swatches: At(name("swatch"), NoKey, ..) is built once per element of array.tabulate; give it a key
```

### 5.2 Frame refusals (host, every frame it validates)

The host computes every canonical address while it converts the frame (app-runtime H3 caches this per subtree).  It
refuses the frame, as it refuses a malformed glyph, when:

| Code | When |
|---|---|
| `refused:ui.address.duplicate` | two addressed nodes of one frame have the same canonical address.  The message names both by kind, address and label. |
| `refused:ui.address.key-form` | a `KeyText` is empty or contains a control character |

A refused frame is a view fault (`Fault(1, ..)`, app-runtime 7.3): the last frame stays on screen and the program is
told.  The landing runs of an application (section 10) render every scenario state at three sizes and both themes, so
duplicates that only data can produce are found there, not by users.

### 5.3 Stability rules

| Change | Effect on canonical addresses | Why |
|---|---|---|
| window size | none for nodes present at both sizes.  A node that a `Responsive` branch drops, that a `Scroll` clips, or that an `Overflow` moves into its "more" menu keeps its address and gains a state (`offscreen`, `overflowed`) or is absent.  The driver reaches what it can (section 6.3). | addresses carry no position or size |
| theme | none | names are literals and keys are data; the style is not an input of either |
| layout change (dock moved, container changed) | none | layout containers are transparent (4.1) |
| list reorder, insertion, deletion | none for the items that stay | items are keyed |
| rename of an item | none (the key is not the label) | selectors by label follow the new label |
| relabelling, translation | none | names are not labels |
| a control changes kind (`Button` to `IconButton`) | none | the role is not identity |
| the program renames a `Name` literal | the address changes | a deliberate change of the interface, visible in review as a changed literal |

**Window-size check (acceptance criterion).**  For one application state, take the dumps at 1280x720, 1920x1080 and
2560x1440 in both themes.  For every address present in two dumps, the role, the label and the state must be equal.  An
address present in one dump and missing from another must lie under a `Responsive` branch that the smaller size did not
choose, or be `offscreen` or `overflowed` in it.  `noema-app addresses --compare DUMP...` prints every violation by
address.

### 5.4 Where the numeric id is still allowed

`At.id` is the routing handle: `step` reads it, and so does the route-totality check of an application.  It never
appears in the view dump, an intent, a trace annotation, a scenario or an AccessKit node.  The host keys its own state
(focus, the open dropdown, the pressed button, the egui widget id, the AccessKit node id) by a hash of the canonical
address, not by `id`.  Two nodes may therefore share an `id` (two buttons that do the same thing), but they may not share
an address.

## 6. The driver resolution API

### 6.1 In the host (Rust, `src/address.rs`)

```rust
pub struct Selector(Vec<SStep>);                      // parsed once: Selector::parse(&str) -> Result<Selector, ParseError>
pub struct Resolved {
    pub address: String,                              // canonical
    pub role: Role, pub label: String, pub value: String, pub state: States,
    pub rect: Rect,                                   // laid-out rectangle in points, after clips and scroll
    pub hit: Vec<Rect>,                               // the parts of `rect` where a hit test returns this node (4 at most)
    pub surface: Option<SurfaceAt>,                   // a canvas: surface size, origin, scale (pixel -> point)
    pub reach: Vec<ReachStep>,                        // what must happen first: open a menu, scroll, open "more"
}
pub enum ResolveError { Absent { nearest: Vec<String> }, Ambiguous(Vec<String>), Covered { by: String }, Unreachable(String) }

impl Session { pub fn resolve(&self, sel: &Selector) -> Result<Resolved, ResolveError> }   // against the frame on screen now
```

- **Matching.**  Each step of the selector matches the addressed children (or, for `**`, the descendants) of the nodes
  matched so far, in tree order.  The step's filters apply left to right to that ordered list.
- **Exactly one.**  The result must be exactly one node.  No match is `Absent`, with the three nearest canonical
  addresses by edit distance.  More than one is `Ambiguous`, with all of them.  A driver never picks "the first".
- **Hit area.**  `hit` is the rectangle minus the interactive descendants drawn over it and minus any node drawn later
  that takes the pointer (a modal, an open popup).  The human-input model aims inside `hit`, never just "the centre",
  so a click on a row cannot land on the row's eye button.  An empty `hit` is `Covered`, naming the node on top.
- **Disabled nodes resolve.**  Clicking a disabled control is a legitimate step: the scenario then checks that nothing
  happened.

### 6.2 Real input on a resolved address

The intent runner (`intent.rs`) takes `@selector` wherever it takes `ui:ID` today, plus canvas coordinates on an
addressed canvas:

```text
click @layers/layer[label='Layer 2'] ctrl
double-click @layers/layer#12/name
drag @layers/layer[label='Layer 3'] @layers/layer[label='Layer 1'] above
stroke @canvas 3,4 20,4 20,20                # surface pixels, through Resolved.surface
wheel @canvas 10,12 0 3 ctrl
type #FF8800
key ctrl+Z
menu @file/export/png                       # follows Resolved.reach: open `file`, hover `export`, click `png`
snapshot after-first                        # write the view dump and every canvas readback now (section 7.3)
```

The human-input model (input-injection 8.1) turns each intent into timed platform events, unchanged.  Resolution
happens when the intent starts, against the frame on screen, as a person aims at what they see.  The result is platform
input, so it goes through the same winit-to-egui translation as a person's input (WG-6850).  The OS-level driver
(`osinput.rs`) plays the resulting trace the same way.

### 6.3 Reaching a node that is not directly clickable

`Resolved.reach` lists the user actions that make a node clickable.  The runner performs them as intents before the
step, so they are recorded as real input too:

| Node state | Reach steps |
|---|---|
| `hidden` in a closed menu | click each closed ancestor menu title, hover each `Sub` |
| `hidden` option of a closed dropdown | click the dropdown |
| `offscreen` in a `Scroll` | wheel notches over the scroll area until the node's rectangle is inside the viewport (at most 200 notches, else `Unreachable`) |
| `overflowed` | click `<container>/more` |
| under a modal that does not own it | none: `Covered` |

### 6.4 Outside the host

`noema-app resolve DUMP SELECTOR` prints the resolved line or the error, using the same code.  An external driver (a
Python runner, a UI Automation client) resolves against a dump, or, through AccessKit, finds the node whose
`AutomationId` is the canonical address.

## 7. The view-dump format, version 2

### 7.1 Shape

Header lines first, then one line per addressed node in tree order, then one line per unnamed text in its scope.  Fields
are separated by a tab.  Strings use `char::escape_default`, as traces do, so a tab or a newline inside a label cannot
break a line.

```text
view 2
screen 1920 1080
ppp 1
theme dark
pointer 812.25 433.5
focus layers/layer#12
layers	panel	1600 40 320 900	enabled	Layers	-	-
layers/add	button	1602 60 24 24	enabled	New layer	-	tip=New layer above the selection
layers/layer#9	region	1602 120 316 30	enabled	Layer 1	Normal, 100%	-
layers/layer#9/visibility	toggle	1604 124 22 24	enabled,selected	Hide Layer 1	-	icon=ui:icon.eye
layers/layer#12	region	1602 150 316 30	enabled,selected	Layer 2	Normal, 100%	-
layers/layer#12/opacity	dropdown	1786 154 56 24	enabled	Opacity	100%	options=0%|25%|50%|75%|100%
canvas	canvas	330 40 1260 900	enabled	Sprite	-	surface=1 64x64 origin=346,48 scale=14
file	menu	0 0 40 20	enabled	File	-	-
file/save	item	0 0 0 0	enabled,hidden	Save	-	shortcut=Ctrl+S
layers/~text	text	1604 920 200 16	-	3 layers	-	-
```

| Column | Content |
|---|---|
| 1 address | canonical.  `<scope>/~text` marks an unnamed text inside a scope.  It is not an address, only where the text was found. |
| 2 role | section 3.4 |
| 3 rect | `x y w h` in points, after layout, clips and scroll.  `0 0 0 0` when `hidden`. |
| 4 state | comma-separated flags (7.2), `-` for none |
| 5 label | the accessible name (`std.ui.Label`); for a text, the text |
| 6 value | the current value as a person reads it: a field's text, a number, the face text of the selected option, a menu entry's checked mark (`checked`), a row's description; `-` for none |
| 7 extra | `key=value` pairs, separated by a space: `tip`, `icon` (the `Pic` name), `options`, `shortcut`, `surface` geometry, `min` and `max` |

### 7.2 State flags

`enabled`, `selected` (a selected button, tab, region, option), `checked` (checkbox, checked menu entry, a `Toggle` that
is on), `focused`, `expanded` (an open menu or dropdown), `pressed` (the primary button held on it), `hidden` (in a
closed menu or popup), `offscreen` (clipped by a scroll viewport), `overflowed` (inside an `Overflow`'s "more" menu).

### 7.3 When it is written

- `record --view-dump FILE`, at the end, as today.
- At each `snapshot NAME` intent (`DIR/view-NAME.txt` plus `DIR/canvas-NAME-<address>.png` for every addressed canvas),
  with `record --snapshots DIR`.  A behaviour scenario can then assert between steps.
- `window --dump-on F12` in a live window, for a person reporting a bug.

The old format (`KIND ID X Y W H FLAGS TEXT`) is printed by `--view-dump-v1` until the last reader moves (section 11).

## 8. Recording and replay

### 8.1 Traces name addresses

A platform trace (input-injection section 7) gains one line kind, so it becomes `format 3`.  A format-2 decoder refuses
the new line at its line number, as the format rule requires:

```text
t T press layers/layer#12 primary ctrl
t T release layers/layer#12
t T key layers/layer#12/name F2
```

- **When they are written.**  The host writes a `t` line whenever a button press or release, a wheel, or a key with focus
  lands on an addressed node.  It writes them for live recordings, synthetic intent sessions and OS-level drives alike.
  The line records the canonical address of the node the hit test returned, so a recording of a person's session says
  what they clicked, not only where.
- **On replay.**  A `t` line is not input; the platform lines are.  Replay re-runs the hit test at that event and
  compares.  A difference is reported, `replay.target-moved: line 214 pressed layers/layer#12, now hits
  layers/layer#9`, and the replay continues.  The transcript comparison still decides whether the replay is identical.
  A layout change that sends recorded clicks somewhere else is therefore named, instead of surfacing as an unexplained
  transcript difference.
- **`noema-app intents TRACE`** turns a trace's `t` lines and its typing into an intent script with `@address` targets.
  A recorded session becomes a script that still works after the layout changes.  It also gives the generator of
  WG-6970 a corpus of sessions written in addresses.

### 8.2 Assistive input is replayable too

An AccessKit action request (a screen reader's "activate") becomes a platform line `p T access <address> <action>`.  It
is recorded, replayed and delivered as `Click(id, ClickInfo(.., source: Keyboard))`.  The action names its target by
address, so the replay delivers it to the same node even when the layout differs.  Today the shim drops these requests
during a drive.

### 8.3 What the human model needs from the address

`hit` (6.1) replaces the rectangle of `Layout.rects`.  The surface geometry replaces `canvas_points`.  Nothing else in
the human model changes.

### 8.4 The input model of each role (for WG-6970)

The roles carry a closed table of the inputs a person can apply to them.  A generator of input sequences reads it with
the dump; it needs nothing application-specific:

| Role | Inputs |
|---|---|
| `button`, `toggle`, `radio`, `tab`, `item`, `option`, `region` | click (primary, secondary, middle), double-click, with any of Shift, Ctrl, Alt; Enter or Space with focus |
| `checkbox` | click; Space with focus |
| `field` | click, double-click, type text, key chords with focus, Escape, Enter, Tab |
| `number`, `spin` | as `field` with digits; Up, Down; the wheel (`spin`) |
| `slider` | drag the thumb, click on the track, Left, Right, Home, End |
| `dropdown` | click, then an `option`; Alt+Down, Up, Down, Enter, Escape |
| `menu` | click, hover (to open a `Sub`), Escape |
| `canvas` | press, stroke through surface pixels, release, with buttons and modifiers; wheel with modifiers; hover |
| `panel`, `list`, `row`, `dialog`, `toolbar`, `group`, `text`, `image` | none (wheel over a scrolled scope) |

Application-wide key bindings are not in this table: the application declares them.  Menu entries carry their
`shortcut`, and a binding table outside menus is an application record (its spec), which the generator reads beside
the dump.

## 9. Accessibility: the same tree

The host builds the AccessKit tree from the same walk that computes addresses:

| AccessKit field | From |
|---|---|
| node id | a hash of the canonical address (stable across frames, so assistive technology keeps its place across reorders) |
| `author_id` | the canonical address: UIA `AutomationId`, AT-SPI accessible id, macOS identifier |
| role | section 3.4 |
| label | `std.ui.Label` |
| value | column 6 of the dump |
| description | `tip` |
| `toggled`, `selected`, `disabled`, `expanded`, hidden | the state flags |
| children | the addressed children, in tree order: the reading and focus order |
| bounds | the laid-out rectangle |

Possible conflicts, and how this design avoids them:

| Conflict | Resolution |
|---|---|
| The accessible name changes with state ("Hide Body" / "Show Body"), so an address built from labels would break on every toggle | addresses never come from labels (4.1); the label is free to change |
| Two rows may show the same name ("Layer 1" twice), which a screen reader tolerates but a test cannot | identity is the key; label selectors that match two nodes are refused as ambiguous, and the scenario adds a position or a state |
| A row's accessible name should be its item's name, but an application may pack extra facts into it ("Layer 2, Multiply, 80%") | packing them in breaks exact label selectors.  The facts belong in `value` (column 6, AccessKit value), and selectors use `[value*='Multiply']`.  An application spec that requires them in the name should move them to the value. |
| Layout wrappers would make a deep, noisy reading tree | they are transparent for both (4.1) |
| Host-drawn popups (dropdown options, "more" menus) are not in the program's tree | they are host-generated nodes with addresses (4.4), so they are in both trees |
| Hidden menu entries | present with `hidden`, which AccessKit exposes as a collapsed menu's children.  Selectors can name them; reach (6.3) opens the menu first. |
| `Toggle` and `Radio` buttons look alike to egui | `At.role` says which, so the screen reader announces "toggle button, pressed" or "radio button, selected" |

Visible text that a person reads but that is not a control (a status line, a counter) is a `NamedText` when tests need
it by name.  Otherwise it appears in the AccessKit tree as a label of its scope, and in the dump as `~text`.

## 10. Checks an application gets

| Check | Where | Reads |
|---|---|---|
| the build refusals of 5.1 | `noema-emit-app` and `--check` | kernel terms |
| `refused:ui.address.*` | every frame | the frame |
| `noema-app addresses --compare` (5.3) | the application's landing: dumps of its scenario states at three sizes, both themes | dumps |
| every interactive node of a dump has a route (the application's own check, such as a route table keyed by address pattern) | the application's landing | dumps |
| `replay.target-moved` | every replay | traces |

## 11. Migration from numeric ids

The order follows what unblocks what:

1. **Types.**  Add `Name`, `Key`, `Role`, `At` and `Scope` to `std.ui`.  Change the constructors as in 4.2.  The
   application sources that build them stop compiling, so the change is visible everywhere at once.  The emitted bridge,
   the host model and the language reference are regenerated.
2. **Mechanical rewrite of applications.**  For each id-carrying node, `At(name("…"), NoKey, Auto, <old id expression>)`
   keeps routing unchanged.  The author chooses names; the `address.*` refusals then point at every arithmetic
   family (`30000 + 2 * R`, `21000 + I`), each of which needs a key (`KeyNum(layer_id)`, `KeyNum(I)`).
3. **Nesting.**  Move each row's controls into the row's node (4.3), and wrap each panel and dialog in a `Scoped`.
4. **Host.**  Compute addresses and key host state by them.  Write dump v2, the `@selector` intents, `snapshot`, trace
   format 3 and the AccessKit fields.  Keep `ui:ID` intent targets and `--view-dump-v1` working.
5. **Tests and scenarios.**  Rewrite every `ui:ID` and `canvas:ID` target as `@selector`.  Rewrite route tables and
   interaction checks keyed by id expressions (`34000 + R`) as address patterns (`layers/layer#*`).
6. **Removal.**  Delete `ui:ID` targets, `menu ENTRY-ID`, the script verbs that take ids, `--view-dump-v1` and
   `MENU_TITLE_BASE`.  After this step `At.id` exists only for routing.
7. **Later, if the owner chooses Q3 (b):** remove `At.id` and route by typed messages.

Legacy traces (format 1 and 2) keep replaying: they are coordinates, so nothing about them names an id.

## 12. Owner questions (hard to reverse)

### Q1. Is the role part of the canonical address?

- (a) **No.**  Canonical is names and keys (`layers/layer#12/visibility`); the role is a column of the dump and an
  optional check in selectors.
- (b) Yes.  Canonical is `panel:layers/region:layer#12/toggle:visibility`.  It reads better, but a widget-kind change
  breaks every recording and scenario that names it.
- (c) The role only on scopes.

**Recommendation: (a).**  Identity should not change when the widget does, and selectors already allow a role where a
reader wants one.

### Q2. Where the address is declared in std.ui

- (a) **A field.**  `at: std.ui.At` replaces `id: u32` on every interactive constructor; `Scoped` and `NamedText` are
  added; menus get names.
- (b) A wrapper node, `Named(at, Node)`, around existing constructors.
- (c) No declaration: the host derives names from labels and positions.

**Recommendation: (a).**
- (a) makes a missing address impossible by construction, so the build refusal is a type error, and it carries the
  routing id with it.
- (b) cannot be checked at build time, because a helper returns an unwrapped button and the caller wraps it, so the
  check would be dataflow.  It also leaves a node and its name able to drift apart.
- (c) is what this design exists to remove: labels change with state and language, and positions change with layout.

### Q3. The routing handle

- (a) **Keep `At.id: u32` for routing**, private to the program; events unchanged.
- (b) Typed messages: `std.ui.Node(M)`, `Frame(M)`, `Event(M)` generic in the application's message type.  A node carries
  `on: M` (`ToggleVisible(layer_id)`) and `Click(M, info)` returns it, as in Elm.  Unrouted controls become impossible
  (an exhaustive `case` on `M`), and so does the index-routing hazard of section 1.  This is a larger change to the
  emitted bridge (the host holds program values opaquely), to every application, and to route checks (which then become
  unnecessary).
- (c) Events carry the address (a path of names and keys), and `step` matches on it.  This makes routing depend on test
  names and matching on strings.

**Recommendation: (a) now, and decide (b) as its own task.**
- Under (a) addressing does not wait for a change to every `step`.
- (b) is the cure for the routing failures of section 1.  It reuses `At` unchanged except for its `id`
  (`At(M) = Mk(name, key, role, on: M)`), so (a) does not block it.
- The index-routing hazard stays under (a).  An application avoids it by routing items by key: `At.id` is then a
  family base and the key is looked up from the event's node.  That needs `Click` to carry the node's key (one `Key`
  field), which is worth adding if (b) is refused.

### Q4. Names are literals only

- (a) **Yes.**  `std.ui.Name` is built only from a string literal (refusal `address.name-literal`), and dynamic identity
  is a `Key`.
- (b) Names may be computed.

**Recommendation: (a).**
- The set of names becomes a static fact of the source.  The schema of every address an application can show is
  readable at build time, which is what lets a generator (WG-6970) and a coverage count ("addresses never reached by
  any scenario") exist.
- It also keeps data out of names: data belongs in keys.

### Q5. Key types

- (a) **`KeyNum(u64)` and `KeyText(str)`**
- (b) `u64` only

**Recommendation: (a).**  Many lists are identified by text (recent files, font names, named palettes).  Hashing a text
to a number would hide it from the reader of a dump, and collisions would not be checked.

### Q6. A duplicate at run time

- (a) **Refuse the frame**: a view fault, the last frame stays, and the program gets `Fault(1, ..)`.
- (b) A finding: reported, and the frame is drawn with the duplicates suffixed `~2`.
- (c) Refuse in test hosts, report in shipped builds.

**Recommendation: (a)**, like every other `refused:ui.*`.  A duplicate address is a program defect that would make
assistive technology and tests act on the wrong node.  Landing renders every scenario state at three sizes and both
themes, so it is found there first.

### Q7. Roles the constructor cannot tell

- (a) **`At.role = Auto | Toggle | Radio`**
- (b) New constructors `ToggleButton` and `RadioButton`
- (c) Derive the role from `selected`

**Recommendation: (a).**
- It is the smallest change that gives a screen reader the right announcement.
- (b) multiplies constructors by every face kind.
- (c) cannot tell a current tool from a toggle that is on.

### Q8. Dump encoding

- (a) **Tab-separated lines with `escape_default`** (7.1)
- (b) JSON lines

**Recommendation: (a).**  It is the same encoding rules as traces, with no serialiser in the host, and readable in a
diff.  Its readers are a few small parsers.

### Q9. Name syntax

- (a) **Lower-case ASCII kebab, 1 to 48 characters**
- (b) Any Unicode identifier
- (c) Mixed case

**Recommendation: (a).**  Names are identifiers for code and automation, not text people read; that is the label.  One
case rules out `Save` against `save`.

## 13. What the prototype showed

The selector parser and resolver (section 3.2), run over a version-2 dump of a layer panel, a menu and a recent-files
list:

- **Grammar.**  It parses without lookahead.  It refused seven malformed selectors: empty segment, upper case, trailing
  `/`, unquoted match, unknown role, empty key, unknown state.
- **Resolution.**  A label selector matching two rows named "Layer 1" was refused as ambiguous, and `[label='Layer
  1'][2]` resolved it.  `**/visibility` was ambiguous across rows.  A quoted text key with a doubled quote
  round-tripped.  `button:layers` was absent because the role did not match.
- **Gap found.**  A naive split of canonical addresses on `/` breaks on a text key that contains `/`.  Canonical
  addresses must be parsed with the grammar, never split.  The host and every reader use one parser, and
  `noema-app resolve` exposes it to tools that are not written in Rust.

## 14. What implementation touches, by dependency

1. `Noema/Lib/Stdlib/Ui.lean`: the types and constructors of 4.2, the documentation table, `uiTypes`.  The language
   reference is regenerated.
2. `codegen` and `NoemaTests/AppEmit.lean`: the `address.*` refusals of 5.1 (next to `Codegen.Totality`), and the
   bridge for the changed constructors.
3. `runtime/noema-host-egui`:
   - `model.rs` (`At`, `Scoped`, `NamedText`)
   - frame validation (`refused:ui.address.*`)
   - a new `address.rs` (address computation, the selector parser, `resolve`, `hit`, `reach`)
   - `ui.rs` (egui ids and host state keyed by address hash; menu titles by name; AccessKit fields)
4. Host drivers:
   - `script.rs` (`dump_view` version 2, `snapshot`)
   - `intent.rs` (`@selector` targets, reach steps)
   - `trace.rs` (format 3, `t` and `access` lines)
   - `headless.rs` (replay target check)
   - `bin/noema-app.rs` (`resolve`, `intents`, `addresses --compare`, `--snapshots`)
5. Example applications and `NoemaTests/HostTest.lean`: migrated to `At`.  One test proves each refusal, one proves
   stability across reorder, and one proves ambiguity.  This stays within the test budget.
6. Applications (outside Noema): steps 2, 3 and 5 of section 11, then step 6 here.
