# Semantic element addressing in std.ui (WG-6968)

Status: implemented in Noema (steps 1 to 5 of section 14; the owner's answers to section 12 are recorded on WG-6968).
Applications outside Noema migrate as section 11 describes.  Where the implementation differs from this text, the
section says so under "As implemented".  Scope: `std.ui` and `std.app` (`Noema/Lib/Stdlib/Ui.lean`), the application emission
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
  Every canonical address is also a selector that matches itself.  It matches only itself unless one of its segments
  has no key and a sibling of the same name has one: a step without `#` matches any key (3.2), so the selector is then
  ambiguous and is refused as such, never resolved to "the first".

The role is not part of a node's identity.  A selector may name it (`toggle:visibility`), and resolution then checks it.
A button that becomes an icon button keeps its canonical address, and a selector without a role still finds it.

### 3.2 Grammar

```text
canonical := seg { "/" seg }
seg       := name [ "#" key ]
name      := lower { lower | digit | "-" }            1 to 48 characters; lower = a..z; not a reserved name (4.4)
key       := "0" | nzdigit { digit }                    a u64 in decimal, no leading zero, at most 20 digits (KeyNum)
           | "'" { char | "''" } "'"                  a text key (KeyText); a quote is doubled; any other char as is

selector  := sstep { "/" sstep }
sstep     := "**"                                       this node or any descendant (at any depth)
           | [ role ":" ] ( name | "*" ) [ "#" key ] { filter }
role      := one of the role words of section 3.4
filter    := "[" ( position | state | match ) "]"
position  := nzdigit { digit } | "last"                1-based among the nodes the step has matched so far
state     := [ "!" ] flag                              flag one of section 7.2's state words
match     := attr op "'" { char | "''" } "'"          attr: label | value;  op: "=" exact, "^=" prefix, "*=" contains
```

- Whitespace is not allowed outside quotes.
- A name never contains `.`, `:`, `#`, `/`, `[`, `~` or a quote.  The parser needs one character of lookahead: after a
  word it reads `:` (the word was a role), `#` (a key follows), `[` (a filter follows), `/` or the end.  Role words are
  also valid names (`menu`, `item`, `text`), so `menu` alone is a name and `menu:file` is a role and a name.
- The `**` step and the filters exist only in selectors.  A canonical address has neither.  `**` may not follow `**`
  (refused as malformed); it may be the first or the last step.
- In a canonical address `#` always marks a key, so `layer#12` (an item) and `layer` (a single node named `layer`) are
  different addresses.
- **In a selector, a step without `#` matches the name whatever the key** (`layers/layer` matches `layers/layer#9`,
  `layers/layer#12` and an unkeyed `layers/layer`).  `#key` restricts the step to that key.  There is no `#*`: the bare
  name is the "any key" form.
- A text key is always quoted, so `recent/file#'notes/a.png'` is one segment.
- **Comparison.**  Names compare as ASCII.  Keys, labels and values compare as Unicode scalar sequences, byte for byte
  in UTF-8, with no normalisation and no case folding.  The dump's escaping (7.1) is transport only: a resolver reading
  a dump unescapes first, so `[label='Café']` matches a dump line that shows `Caf\u{e9}`.  An application that builds
  text keys from user input should normalise them (NFC) itself; the host does not.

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

**Keys are program data, not user terms.**  A `KeyNum` is usually an internal identifier (a layer id, an index into a
table), so `layers/layer#12` means "whatever the program numbered 12".  That is the right identity for the host's
state, for traces and for replay, but a behaviour check written by a person should not depend on how the program numbers
its items: it selects by label, value, state or position instead.  Applications may enforce this for their own
scenario formats; the selector grammar allows keys everywhere.

**Positions and filters apply to the union.**  A step collects the matching addressed children of every node the
previous step matched, in tree order, and then applies its filters, left to right, to that one list.  So
`layers/layer[2]` is the second `layer` in the panel, and `**/visibility[2]` is the second `visibility` anywhere.  This
differs from XPath, where `a/b[2]` is the second `b` of each `a`; the union reading is the one that keeps "exactly one"
meaningful.

**Tree order is display order.**  Positions, `Order` observations of test formats and the AccessKit reading order all
use tree order.  For them to mean what a person sees, a program lists the items of a list in the order it draws them
(top to bottom, then left to right).  `noema-app addresses --order DUMP` reports every addressed scope whose children's
rectangles are not in that order (a finding, not a refusal), so a view that lists rows in another order than it draws
them is found before a positional selector or a reading order goes wrong.

### 3.4 Roles

Roles are a closed vocabulary.  Each one maps to one AccessKit role (section 9) and one input model (section 8.4):

| Role | From | AccessKit role |
|---|---|---|
| `button` | `Button`, `IconButton`, `GlyphButton`, `FaceButton`, `CellButton` | `Button` |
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
| `scope` kinds: `panel`, `list`, `row`, `dialog`, `popup`, `toolbar`, `group` | `Scoped(.., kind, ..)` (section 4.2) | `Pane`, `List`, `ListItem`, `Dialog`, `Menu`, `Toolbar`, `Group` |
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
std.ui.Extent = Whole | Window(first: u32, total: u32)     which items of a list the frame holds
std.ui.Scope = Panel | List(Extent) | Row | Dialog | Popup | Toolbar | GroupScope
```

`std.ui.name(s)` is shorthand for `Name.Mk(s)`; both are accepted only with a string literal argument.  A helper may
take a `Name` parameter and pass it on (`view.tool_button(name("pencil"), ..)`): the literal is at the call site, so the
name set stays readable from the source.

**Lists that hold only some items.**  A program that draws only the rows that fit (it computes how many rows its
height allows and builds those) holds a window of its list in each frame.  It says so with `List(Window(first,
total))`: the frame holds items `first` to `first + n - 1` of `total`, in order.  The dump prints it (`extent=12-23/40`,
7.1).  Without it a reader cannot tell "the list has 12 items" from "12 of 40 items fit", and an absent item from an
item scrolled out.  Counting, absence and reach (6.3) use it; the window-size check (5.3) accepts an item that is absent
at a smaller size only under a `Window` extent that excludes it.

**Popups and modality.**  `Popup` marks a program-drawn popup (a context menu, a colour picker).  `Dialog` marks a
dialog.  Neither blocks input today: in the absolute frame a node only takes the pointer if it is interactive, so a
program-drawn dialog over a panel leaves the panel's buttons clickable through its non-interactive parts, for a person
and for a driver alike.  Section 12, Q11, asks whether `Dialog` should become modal in the host.  Until it does, `hit`
(6.1) reports what a person can actually click, and a scenario that expects a dialog to block clicks observes it.

| Constructor (wg-6874 form) | Change |
|---|---|
| `Button`, `IconButton`, `GlyphButton`, `FaceButton`, `CellButton`, `Field`, `Number`, `Canvas`, `Surface`, `Dropdown`, `Checkbox`, `Spin`, `Slider`, `Tab`, `Region` | the first field `id: u32` becomes `at: At`.  The routing id moves into `At.id`, and events carry it as today (Q3). |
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

```text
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

The row's own label should be the item's name (`Layer 2`), not an action phrase (`Select layer Layer 2`): the role
(`region`, announced as a list item) already says it can be activated, a screen reader then reads the name a person
sees, and a selector by label is `[label='Layer 2']`.  This is advice to applications, not a rule the host checks.

**A data-driven strip under literal names.**  A toolbar built by `array.tabulate` over a table of tools cannot give
each button its own literal name without writing one branch per tool.  It gives all of them one name and a key:
`At(name("tool"), KeyText(tool_id), ..)`, addressed `tools/tool#'pencil'`, and selected in user terms as
`tools/tool[label='Pencil']`.  A strip written out by hand may name each button (`tools/pencil`).  Which one an
application has is visible in its dump.

### 4.3 The row's own controls are its children

A control belongs to an item only if it is a descendant of the item's node.  Many absolute frames list a row's controls
as flat siblings of the row, which gives them addresses outside the item.  Migration moves them into the item's
`Region` or `Scoped` children (section 11).  The rule holds in the content tree for free: a row is one subtree.

The flat pattern is common in absolute frames written today: one `array.tabulate` over `rows * controls_per_row`
indices, with a `case` on `index rem controls_per_row` choosing the control and `index / controls_per_row` choosing the
row.  Every row's eye button is then a sibling of every other row's eye button.  Under addressing that pattern must be
rewritten so each row is one `Region` (or `Scoped(.., Row, ..)`) holding its controls; a mechanical rename alone
produces duplicate addresses (5.1 refuses the pattern at build time where it can see it, 5.2 at run time otherwise).

### 4.4 Host-generated nodes

The host draws some interactive things that the program does not list as nodes.  Each gets a fixed address under its
owner:

| Host node | Address | Notes |
|---|---|---|
| a `Dropdown`'s options | `<dropdown>/~option#<index>` | always in the tree, since the program lists them; state `hidden` while the popup is closed, `expanded` on the dropdown while it is open.  The key is the option's index, so it is positional (Q10). |
| a menu title in the `MenuBar` | the menu's own `name` at the bar's nearest addressed ancestor | `MENU_TITLE_BASE + index` disappears |
| an `Overflow` container's "more" button | `<nearest addressed ancestor>/~more` | the container itself is transparent (4.1), so the button hangs under the nearest addressed ancestor.  Two `Overflow`s under one addressed ancestor would collide: that is a frame refusal (`refused:ui.address.duplicate`), and the fix is to wrap each in a `Scoped`.  The items it holds keep their own addresses, with state `overflowed`. |
| a `Scroll`'s bar | none | reached through the wheel over the nearest addressed ancestor; not a target |
| tooltips and the explainer | none | observed as text, not targets |
| a fault box of a `lazy` boundary (app-runtime 7.3) | `<nearest addressed ancestor>/~fault` in the dump only | not an address and not selectable; a reader that finds a fault line under a scope reports an `Absent` or a count in that scope as unreliable, not as a pass |

**Host names (owner decision Q15: option (b)).**  A host-generated segment starts with `~` (`~more`, `~option#3`).  A
program name cannot start with `~` (3.2), so no program name collides with a host one, and programs may use every
name, `more` and `option` included.  There is no `address.reserved-name` refusal.  `~text` and `~fault` mark dump lines
only (7.1) and are never addresses.

## 5. Uniqueness, stability and refusals

### 5.1 Build-time refusals (`noema-emit-app`, `--check`)

| Code | Refused when | Why at build time |
|---|---|---|
| `address.name-literal` | a `std.ui.Name` is built from anything but a string literal (a variable, a concatenation, a call) | names are the static vocabulary of the interface, so the set of every name an application can show is readable from its source without running it (the generator of WG-6970 starts there) |
| `address.name-form` | a name literal does not match the grammar of 3.2 | a malformed name could never be selected |
| `address.missing` | an interactive constructor gets an `At` whose name is the empty literal; cannot occur otherwise | the type gives every interactive node a name by construction |
| `address.sibling-duplicate` | two `At`s with the same literal name and `NoKey` are elements of one array literal of nodes (or children of one constructor), on paths that can both be taken (not the two arms of one `case` or `if`) | the cases that are visible in the source are refused before anything runs |
| `address.repeat-unkeyed` | see below | a node built once per element must carry a key, or sit inside a node that does |

**`address.repeat-unkeyed`, precisely.**  The check looks at each repeated construction whose result becomes an array
of nodes (`array.tabulate(n, I, body)`, `array.map(f, xs)`, `array.concat` of such, a fold that appends nodes).  It
follows calls from the body into non-recursive definitions, carrying which expressions are the element index `I` (or
the element).  For each `At(name, NoKey, ..)` the body can build, it refuses when all three hold:

1. the `At` is not inside the children of a node, built in the same iteration, whose `At` has a key (a keyed row's own
   eye button is fine: `layer#12/visibility`);
2. the branch that builds it is not guarded by an equality of the index itself with a constant (`I == 0 -> title`
   builds once; `(I - 6) rem 7 == 1 -> eye` builds once per row and is refused);
3. the check could follow the body to the `At` (through recursion, a higher-order argument it cannot see, or a value
   read from the state, it does not refuse; 5.2 catches what it misses).

So the check has **no false positives on the patterns it accepts by rule 1 and 2**, and it is **incomplete**: a
duplicate it cannot see (two items with the same key, a helper it cannot follow) is caught by 5.2 at run time.  It
walks the same kernel terms as the totality check (app-runtime 7.1) and prints the same kind of refusal:

```text
REFUSED (address.name-literal): def app.view.tool_button: name(str.concat("tool-", T)) is not a literal; give each tool its own name, or key one name: At(name("tool"), KeyText(T), ..)
REFUSED (address.repeat-unkeyed): def app.view.swatches: At(name("swatch"), NoKey, ..) is built once per element of array.tabulate; give it a key
REFUSED (address.repeat-unkeyed): def app.view.rows_node: At(name("visibility"), NoKey, ..) is built for every index with (I - 6) rem 7 == 1 of array.tabulate in app.view.rows_body; put each row's controls inside a keyed row node
```

**What the build cannot refuse.**  The acceptance criterion of WG-6968 asks the build to refuse "a duplicate address".
A duplicate that only data produces (two list items given the same key, two recent files with one path) is not visible
in the source.  It is refused per frame (5.2) and searched for by the landing runs (section 10).  Section 12, Q14, asks
the owner to accept this reading of the criterion.

### 5.2 Frame refusals (host, every frame it validates)

The host computes every canonical address while it converts the frame.  App-runtime's H3 cache is keyed by the memory
address of the emitted subtree, and a `lazy` hit returns the same subtree wherever the view places it, so a cached
subtree can sit under a different addressed ancestor than when it was converted.  The cache therefore holds addresses
**relative to the subtree's root** and the set of relative addresses it contains; the host joins them to the
ancestor's address when it assembles the frame, and checks duplicates on the joined set.  A cached subtree moved under
another scope gets its new addresses without being converted again.  The host refuses the frame, as it refuses a
malformed glyph, when:

| Code | When |
|---|---|
| `refused:ui.address.duplicate` | two addressed nodes of one frame have the same canonical address.  The message names both by kind, address and label. |
| `refused:ui.address.key-form` | a `KeyText` is empty or contains a control character |

A refused frame is a view fault (`Fault(1, ..)`, app-runtime 7.3): the last frame stays on screen and the program is
told.  The landing runs of an application (section 10) render every scenario state at three sizes and both themes, so
duplicates that only data can produce are found there first.  They are not guaranteed to be found there: a duplicate
key that only a person's data produces (two imported items with one name used as a `KeyText`) can still reach a user,
and then the view is frozen on the last good frame until the state changes so that the duplicate is gone.  Q6 weighs
this.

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
2560x1440 in both themes, with the pointer outside the window and no focus change between them.

- For every address present in two dumps, the role, the label and the value must be equal, and so must the state
  flags except `offscreen`, `overflowed`, `focused`, `pressed` and `expanded`, which depend on geometry or on the
  pointer.
- An address present in one dump and missing from another must be explained by the dump that lacks it: a `choice` line
  (7.1) of a `Responsive` under the same nearest addressed ancestor that chose a different branch than the other dump,
  or a `List(Window(..))` extent on the enclosing list that excludes the item.  Anything else is a violation.
- Labels and values are the full semantic text.  A program that shortens text itself to fit (cuts a name to the
  characters its width allows) makes the text depend on the window size, and the check reports it.  Shortening belongs
  to the host (`Fit.Ellipsis`, app-runtime C14), which draws the shortened text and keeps the full text as the label.

`noema-app addresses --compare DUMP...` prints every violation by address.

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

impl Session {
    pub fn resolve(&self, sel: &Selector) -> Result<Resolved, ResolveError>;      // exactly one, against the frame on screen now
    pub fn resolve_all(&self, sel: &Selector) -> Vec<Resolved>;                  // every match, in tree order (counts, orders, absence)
}
```

`resolve` is for acting: an action needs one target.  `resolve_all` is for observing: "there are three rows",
"these rows, in this order", "no row is selected".  An observation that needs one node uses `resolve` and inherits its
errors.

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
| `overflowed` | click the `~more` button that holds it (4.4) |
| an item outside a `List(Window(..))` extent (absent from the frame) | wheel notches over the list in the direction of the item's index until it is in the frame (at most 200 notches, else `Unreachable`).  Only for a selector by key; a selector by label cannot know where an absent item is, so it is `Absent`. |
| covered by a node drawn later that takes the pointer | none: `Covered` |

### 6.4 Outside the host

`noema-app resolve DUMP SELECTOR` prints the resolved line or the error, using the same code (`--all` prints every
match, as `resolve_all`).  An external driver (a Python runner, a UI Automation client) resolves against a dump, or,
through AccessKit, finds the node whose `AutomationId` is the canonical address.

### 6.5 Muting an address (for mutation checks)

`noema-app record --mute SELECTOR` (repeated) makes the host withhold from the program every event that a node matched
by the selector produces: `Click`, `Toggled`, `Choice`, `NumberChanged`, `NumberCommitted`, `TextChanged`,
`FieldCommitted`, `MenuPick`, `CanvasPointer` and `SurfacePointer`.

- The platform input is unchanged and egui still reacts to it (focus moves, a dropdown opens, a pressed look is drawn),
  so the run differs from the normal one only in what the program hears.  This is the "route removed" mutation of a
  test format, made without rebuilding the application.  Dropping the platform events instead would also change egui's
  own state and confound the result.
- The selector is resolved against each frame when the event is produced.  If it matches nothing in that frame, nothing
  is muted; if it is ambiguous, the run stops with `mute.ambiguous`.
- `Key` events are not muted: std.app delivers them to the program, not to a node.  A test format checks key steps by
  deleting them instead.
- The trace records the mute list in its header (`mute SELECTOR`), so a replay of a muted run mutes the same events and
  stays byte-identical.

Muting is general: any application's test format can use it.

## 7. The view-dump format, version 2

### 7.1 Shape

Header lines first, then one line per addressed node in tree order, then one line per unnamed text in its scope.  Fields
are separated by a tab.  Strings use `char::escape_default`, as traces do, so a tab or a newline inside a label cannot
break a line.  That escapes every non-ASCII character too (`é` is `\u{e9}`); readers unescape before comparing (3.2).

Today's dump (`script.rs`, `dump_view`) is a pure function of the program's node list: it has no laid-out rectangles
after clipping, no host state (focus, an open dropdown, the pointer) and no window title.  Version 2 needs all three,
so it is written by the session from the frame as laid out and drawn, not from the node list alone.

```text
view 2
screen 1920 1080
ppp 1
theme dark
title plain.sprite - Example
pointer 812.25 433.5
focus layers/layer#12
busy 0
choice layers 0 1
layers	panel	1600 40 320 900	enabled	Layers	-	-
layers/add	button	1602 60 24 24	enabled	New layer	-	tip=New\u{20}layer\u{20}above\u{20}the\u{20}selection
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
| 7 extra | `key=value` pairs, separated by a space: `tip`, `icon` (the `Pic` name), `options`, `shortcut`, `surface=WxH origin=X,Y scale=S` for a surface or canvas (the picture's size in pixels, its top left in points and its scale), `min` and `max`; `hit=x,y,w,h;...` when the hit area (6.1) is not the whole rectangle, and `hit=-` (or `hit=-:ADDR`, naming the node on top) when the node is covered; `extent=FIRST-LAST/TOTAL` on a `List(Window(..))` scope, `extent=-` on a whole list |

Escaping rules of the columns (as implemented in `address.rs`):

- A label or value that is empty is written `-`, and one that is exactly `-` is written `\u{2d}`, so a reader never takes
  a real `-` for "none".
- Inside the extra column a space within a value is written `\u{20}`, so the pairs split on spaces
  (`tip=New\u{20}layer\u{20}above\u{20}the\u{20}selection`).
- The address column is the canonical address as it is: it holds no tab or control character (5.2 refuses them in
  keys), so it needs no escaping.

Header lines:

| Header | Content |
|---|---|
| `title` | the window title, as the program's last `WindowSetTitle` set it (`-` if never set) |
| `focus` | the address of the node with keyboard focus, `-` for none |
| `busy N` | the number of running jobs and unanswered I/O requests at the moment of the dump (app-runtime 8); a test format takes its observations at `busy 0` (7.3) |
| `choice ADDR I B` | the `I`-th `Responsive` (in tree order) under the nearest addressed ancestor `ADDR` chose branch `B`; the window-size check uses it (5.3) |

A `lazy` boundary that faulted appears as `ADDR/~fault	fault	RECT	-	DEF	MESSAGE	-` under its nearest addressed
ancestor (4.4).

### 7.2 State flags

`enabled`, `selected` (a selected button, tab, region, option), `checked` (checkbox, checked menu entry, a `Toggle` that
is on), `focused`, `expanded` (an open menu or dropdown), `pressed` (the primary button held on it), `hidden` (in a
closed menu or popup), `offscreen` (clipped by a scroll viewport), `overflowed` (inside an `Overflow`'s "more" menu).

### 7.3 When it is written

- `record --view-dump FILE`, at the end, as today.
- At each `snapshot NAME` intent (`DIR/view-NAME.txt` plus `DIR/canvas-NAME-<address>.png` for every addressed canvas),
  with `record --snapshots DIR`.  A behaviour scenario can then assert between steps.  The canvas file name holds the
  address in a file-safe form (every byte outside `a-z0-9-` written as `_XX` in hex), since an address can contain
  `/`, `#` and quotes.
- **When the snapshot is taken.**  `snapshot NAME` first runs frames until the session is settled: no running job, no
  unanswered I/O request, no queued event, and the frame after the last delivery drawn (at most 10,000 frames of
  virtual time, else the intent fails with `snapshot.unsettled`).  A live job's end arrives at a machine-dependent frame
  (app-runtime 8.2), so a fixed `wait` before a snapshot makes the observation depend on the machine; settling does not.
  Timers (`TimerWakeAt`) do not count as unsettled, so a blinking caret cannot hold a snapshot forever; behaviour that
  depends on time uses `wait`.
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
during a drive (`shim.rs`) and passes them to egui unrecorded in a live session, so a live recording with a screen
reader does not replay.  Reporting an assistive activation as `Keyboard` is a stand-in: it is not a key press, and an
application cannot tell the two apart.  Q13 asks whether `ClickSource` gains `Assistive` (`ClickInfo` is a record so
that such a field can be added).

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
`shortcut`.  A binding outside menus (a tool key, F2 on a focused row) is visible to nothing in std.ui today: `Key`
events go to the program, not to a node.  A generator that knows only the dump would therefore never press them, or
would press every key.  Q12 asks whether `std.app` gains a declared binding table that the host prints in the dump
(`bind ctrl+Z`, `bind F2 layers/layer`), which makes the generator's input model complete from Noema alone.  Reading the
application's spec for bindings instead would make the generator application-specific.

**What the generator also needs, and has.**  Everything above is read from one dump per step: the generator resolves
the next target in the frame on screen, as a person would.  It does not need a static schema of every path the
application can show; the build gives only the set of names (Q4), which is enough to refuse a test that names a node
the application never declares, not to list every path.  It needs `hit` (to aim where a click lands), `reach` (to make
a hidden node clickable), the `busy` header (to know when the frame shows the result) and the seed of the human model
(so a generated sequence replays).

**Gaps in the input model.**  Drag-and-drop between nodes (`drag @A @B`) is real input, but std.app has no event that
reports a drop onto a node; a drop is seen by the program only as a press on one node and a release elsewhere, which a
`Region` does not report.  Until std.ui gains a drop event, the generator does not produce drags between nodes, and a
behaviour that needs one (reordering rows by drag) cannot pass.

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
| egui builds the AccessKit parent of a widget from the `Ui` it was added in, and the host adds every node of an absolute frame to one `Ui`, so today's AccessKit tree is flat | each `Scoped`, keyed `Region` and `Menu` opens a child `Ui` with the address hash as its id, so egui's parents are the addressed ancestors.  Without that, `children` in the table above is not what assistive technology sees. |
| egui derives the AccessKit node id from the egui widget id; the host's widget ids today mix the numeric id and the position (`("noema-hint", label, x, y)` for hints) | the egui id of an addressed node is the address hash (5.4), so the node id is stable across reorders; an unaddressed hint keeps its current id |
| A row labelled with an action ("Select layer B") rather than its name | the role already announces that it can be activated; the name a person sees should be the label (4.2).  The host does not enforce this. |
| Focus order: egui moves focus with Tab in the order widgets were added, which is tree order | the same rule as display order (3.3): a program lists nodes in reading order, and the order finding of `addresses --order` covers focus order too |
| Hidden nodes in a scrolled-away or windowed list | an `offscreen` node is exposed with AccessKit's `clips_children` on its scroll parent; an item outside a `Window` extent is not in the tree, and the list scope exposes `total` as its size of set, so a screen reader still announces "row 13 of 40" |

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
| `noema-app addresses --order` (3.3): tree order against drawn order, a finding | the application's landing | dumps |

## 11. Migration from numeric ids

The order follows what unblocks what:

1. **Types.**  Add `Name`, `Key`, `Role`, `At` and `Scope` to `std.ui`.  Change the constructors as in 4.2.  The
   application sources that build them stop compiling, so the change is visible everywhere at once.  The emitted bridge,
   the host model and the language reference are regenerated.
2. **Mechanical rewrite of applications.**  For each id-carrying node, `At(name("…"), NoKey, Auto, <old id expression>)`
   keeps routing unchanged.  The author chooses names; the `address.*` refusals then point at every arithmetic
   family (`30000 + 2 * R`, `21000 + I`), each of which needs a key (`KeyNum(layer_id)`, `KeyNum(I)`).
3. **Nesting.**  Move each row's controls into the row's node (4.3), and wrap each panel and dialog in a `Scoped`.  A
   list that builds only the rows that fit declares `List(Window(..))` (4.2).  Text the program shortens itself moves to
   the host's `Fit.Ellipsis` (5.3).  Step 2 alone does not give a valid frame for a flat row pattern: its frames are
   refused as duplicates until this step is done, so steps 2 and 3 land together for each panel.
4. **Host.**  Compute addresses and key host state by them.  Write dump v2, the `@selector` intents, `snapshot`, trace
   format 3 and the AccessKit fields.  Keep `ui:ID` intent targets and `--view-dump-v1` working.
5. **Tests and scenarios.**  Rewrite every `ui:ID` and `canvas:ID` target as `@selector`.  Rewrite route tables and
   interaction checks keyed by id expressions (`34000 + R`) as address patterns (`layers/layer`, which matches every
   key, 3.2).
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

**Recommendation (author, after review): (a1) below, that is (a) with `ClickInfo.key`, now; decide (b) as its own task.**
- Under (a) addressing does not wait for a change to every `step`.
- (b) is the cure for the routing failures of section 1.  It reuses `At` unchanged except for its `id`
  (`At(M) = Mk(name, key, role, on: M)`), so (a) does not block it.
- The index-routing hazard stays under (a).  An application avoids it by routing items by key: `At.id` is then a
  family base and the key is looked up from the event's node.  That needs the event to carry the node's key.

**Sharpened (review).**  The hazard of section 1 is the defect class this design was started for, and under (a) alone
it is not removed for any application.  Carrying the key costs one field: `ClickInfo` is a record precisely so a field
can be added (app-runtime C15), so `ClickInfo.key: Key` can come with step 1 of section 11 at no cost to `step`
functions that ignore it.  `Choice`, `Toggled`, `NumberCommitted` and `FieldCommitted` carry no `ClickInfo`, so they
would need a key field each, which does change their shape.  The owner chooses among:
- (a1) (a) and `ClickInfo.key` now; the other events later or under (b);
- (a2) (a) and a key on every node event now;
- (a3) (a) only, as the first draft recommended.
The review and the author agree on (a1): it fixes the hazard for the clicks that cause it (rows, swatches, list items)
without reshaping the other events.

### Q4. Names are literals only

- (a) **Yes.**  `std.ui.Name` is built only from a string literal (refusal `address.name-literal`), and dynamic identity
  is a `Key`.
- (b) Names may be computed.

**Recommendation: (a).**
- The set of names becomes a static fact of the source, which is what lets a test format refuse a selector naming a
  node the application never declares, and lets a coverage count ("names never reached by any scenario") exist.  It is
  the set of names, not the set of paths: which name appears under which depends on how helpers compose at run time,
  so the paths are known only from dumps.  (An earlier draft said "the schema of every address"; that overstated it.)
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

**What (a) costs (review).**  Landing finds duplicates that the scenarios' data produce, not every duplicate a user's
data can produce.  Under (a), a user whose document holds two items with the same text key sees a view frozen on its
last good frame, with a fault notification, until they change the state so the duplicate is gone; with the view frozen,
they may not be able to.  Under (c) the shipped build keeps working with a defect report, and tests and assistive
technology could act on the wrong one of two nodes.  The choice is between failing loudly for the user and acting
wrongly for assistive technology.  A middle form is (d): refuse in test hosts; in a shipped build draw the frame, give
both nodes no `author_id` and no host state (so nothing can act on the wrong one through an address), and report the
fault.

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

### Q10. The key of a dropdown option

- (a) **The option's index** (`opacity/~option#3`), as written in 4.4.
- (b) `ChoiceItem` gains a `Key`, defaulting to the index.

**Recommendation: (a) now**, since today's option lists are fixed tables.  An option list built from data (font names,
palettes, recent files) reorders, and its options then have positional addresses, which section 1 exists to remove.
(b) is a change to a public type, so it is the owner's; it can be added later without changing addresses of fixed
lists.

### Q11. Modal dialogs

- (a) **No host modality**: `Dialog` and `Popup` are names only; what is clickable is what egui lets a person click.
- (b) `Dialog(modal: bool)`: while a modal dialog is in the frame, the host gives the pointer and keys only to its
  subtree, and `hit` of every other node is empty (`Covered`).

**Recommendation: (a) in this step**, since modality changes input behaviour, not addressing.  Under (a) a program-drawn
dialog does not block clicks to what is under it, which a person may rely on by accident; a test format should not
assume it does.  (b) belongs with the content tree's dialogs.

### Q12. Key bindings in the input model

- (a) `std.app` gains a declared binding table (chord, optional scope address, a description), printed in the dump.  The
  program still receives `Key` events as today; the table is a declaration the host can check (a declared binding that
  no `step` reacts to is a finding of a later check).
- (b) **No declaration**: menus' `shortcut` only; other bindings are known to each application's own tests.

**Recommendation: (a).**  Without it the generator of WG-6970 cannot find the keys that matter without reading an
application's spec, which the owner's direction rules out (addressing lives in Noema so every application gets it).
This is a new public type, so it is the owner's.

### Q13. An assistive technology's activation

- (a) `ClickSource` gains `Assistive`.
- (b) **Report it as `Keyboard`**, as 8.2 does.

**Recommendation: (a).**  The two are different inputs; an application that treats Enter on a focused row differently
from a screen reader's "activate" should be able to.  It is an added constructor of a public enum.

### Q14. "The build refuses a duplicate address"

The acceptance criterion of WG-6968 reads as if every duplicate were refused at build time.  5.1 refuses the duplicates
the source shows and the flat-row pattern; a duplicate that data produces is a frame refusal (5.2) and a landing finding.

- (a) **Accept that reading**: build refusals for what the source shows, frame refusals and landing runs for the rest.
- (b) Make duplicates impossible by type: keyed children only through a constructor that takes a map from key to node,
  so two equal keys cannot be built.  The host would still have to check `KeyText` collisions that come from one map's
  equality being weaker than the address's (no normalisation), and every list in every application changes shape.

**Recommendation: (a).**  (b) moves the check into the data structure at a large cost and still leaves a run-time check.

### Q15. Reserved names

- (a) **`more` and `option` are reserved** (4.4) and refused as program names.
- (b) Host-generated segments start with `~` (`~more`, `~option#3`), and programs may use every name.

**Recommendation: (a)**, since selectors stay readable; the set of reserved words is small and fixed.  If the host
gains more generated nodes, (b) scales better, so this is the owner's choice.

## 13. What the prototype showed

The selector parser and resolver (section 3.2), run over a version-2 dump of a layer panel, a menu and a recent-files
list:

- **Grammar.**  It parses with one character of lookahead (3.2; an earlier draft of this section said "without
  lookahead", which is wrong because a role word is also a name).  It refused seven malformed selectors: empty segment, upper case, trailing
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
   - a new `address.rs` (address computation, the selector parser, `resolve`, `resolve_all`, `hit`, `reach`, muting)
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

## As implemented

- **The binding table (Q12)** is the last field of `std.ui.Frame`, `bindings: array(std.app.Binding)` with
  `Binding = Mk(chord, scope, description)`, so every view declares the bindings of the frame it shows; the dump prints
  `bind CHORD [SCOPE]`.
- **The host model keeps `id` beside `at`.**  Every addressed node of `model.rs` carries its routing `id` and an `At`
  (name, key, role); ids may repeat across a frame, addresses may not.
- **Where the host refuses.**  The headless test host (`Host::address_strict`, the default) refuses a frame with two
  nodes at one address; the window sets it false and draws the frame with those addresses withheld, reporting each once
  on stderr.
- **`t` lines** are written for presses, releases, wheels and keys with focus, by the headless session (recorded intent
  sessions).  A replay compares them and reports `replay.target-moved` with the frame number and the time, not the
  line number of the trace.
- **Assistive activations** (`p T access ADDR click`) are delivered by the headless session as
  `Click(id, ClickInfo(.., source: Assistive, key))`; the live window does not yet record AccessKit action requests.
- **Muting** matches the muted node's routing id, and for a click also its key: a keyed row is muted alone, while the
  other events of a family that shares one id are muted together.
- **`noema-app intents`** turns presses and releases into `click`, `double-click` and `drag` and canvas strokes into
  clicks on the canvas; it does not reconstruct surface pixels.

## Review log (adversarial review)

Each finding, most important first, with what changed.

1. **The build refusal `address.repeat-unkeyed` had false positives and missed the real pattern.**  As written it
   refused any `NoKey` `At` in a repeated body that did not branch on the index through a `case`, which refuses the
   design's own example (a keyed row whose eye button is unkeyed).  It accepted any body that does branch on the index,
   which is exactly the flat pattern of real view code (`array.tabulate` over `rows * 7` indices with
   `case index rem 7`), so every row's eye button got one address and every frame would be refused at run time.
   Changed: 5.1 states the rule precisely (keyed-ancestor exemption, only `I == constant` guards count as "built once",
   no refusal where the check cannot follow), with an example refusal of the flat pattern; 4.3 describes the pattern and
   11 step 3 says steps 2 and 3 land together per panel.
2. **Count, order and absence had no API.**  `resolve` returns exactly one node, but every test format needs "how many
   rows", "in what order" and "none".  Changed: `resolve_all` (6.1) and `--all` (6.4).
3. **Virtualised lists broke the window-size check and absence.**  A view that builds only the rows that fit (common
   today) has items absent at small sizes with no `Responsive` or `Scroll` involved, so the acceptance check would fail
   on correct views, and `Absent` could not tell "no such item" from "not drawn".  Changed: `Scope.List(Extent)` with
   `Window(first, total)` (4.2), `extent=` in the dump (7.1), reach for keyed items outside the window (6.3), the size
   check uses it (5.3), and AccessKit's size of set (9).
4. **The window-size check could not be passed as written.**  It required equal state across sizes, but `offscreen`,
   `overflowed`, `focused`, `pressed` and `expanded` legitimately change with geometry and pointer; it required
   absences to lie under a `Responsive` branch, which the dump could not show because containers are transparent; and
   programs that shorten text themselves make labels depend on width.  Changed: 5.3 lists the excluded flags, adds the
   `choice` header (7.1) as the evidence for a dropped branch, and states that program-side shortening is reported.
5. **Snapshots were nondeterministic.**  Job ends arrive at a machine-dependent frame (app-runtime 8.2), so an
   observation after a save or export depended on a fixed wait.  Changed: `snapshot` settles first (7.3), and the dump
   prints `busy` (7.1).
6. **Selector semantics were ambiguous.**  Whether `layers/layer` matches keyed items, what `#*` means (used in 11 but
   not in the grammar), whether positions apply per parent (XPath) or to the union, whether `**/**` is allowed, how
   labels with non-ASCII compare against an escaped dump, and the claim "read without lookahead" (false: role words are
   also names).  Changed: 3.2 and 3.3 settle each; 11 and the review of 13 corrected.
7. **Muting had no definition in the host.**  The behaviour-scenario design depends on a host flag that this document
   did not have, and dropping platform input (as first proposed there) would change egui's own state.  Changed: 6.5
   defines muting as withholding the program's events from a matched node, resolved per frame, recorded in the trace
   header so replay stays identical; keys are not mutable by address.
8. **The routing hazard that motivated the design stays.**  Q3's recommendation leaves it in place for every
   application.  Left to the owner, sharpened: Q3 now offers (a1) adding `ClickInfo.key` now, which `ClickInfo` was
   made a record for, and recommends it.
9. **Host-generated `more` buttons had no owner address.**  `<container>/more` names a container that is transparent
   and so has no address; two overflows under one scope would collide; a program child named `more` would collide.
   Changed: 4.4 hangs it under the nearest addressed ancestor, makes collisions a frame refusal, and reserves `more` and
   `option` (`address.reserved-name`, Q15).  The dropdown-options row contradicted itself ("present while open" and
   "hidden while closed"); fixed.  Option keys are positional; Q10 added.
10. **Lazy caching and addresses.**  H3 caches by the subtree's memory address, and a `lazy` hit can place the same
    subtree under another ancestor, so cached absolute addresses would be wrong.  Changed: 5.2 caches relative
    addresses and joins them on assembly.  Fault boxes of a `lazy` boundary are now visible in the dump (`~fault`), so a
    reader does not take a faulted scope for an empty one.
11. **Modality was assumed but does not exist.**  6.3 said a node "under a modal" is covered; std.ui has no modal
    concept, and a program-drawn dialog does not block clicks.  Changed: 4.2 says so, 6.3 speaks of nodes drawn later
    that take the pointer, and Q11 asks whether `Dialog` should become modal.  `Popup` scope kind added for
    program-drawn context menus, which had no scope kind.
12. **Accessibility claims did not match egui.**  egui builds AccessKit parents from `Ui` nesting, and the host adds
    every absolute-frame node to one `Ui`, so the "same tree" of section 9 would be flat.  Changed: section 9 requires a
    child `Ui` per scope, keyed row and menu.  Added rows on action-phrase labels, focus order (tree order) and hidden
    items.  The claims about `author_id` were checked against the AccessKit adapters (Windows `automation_id` reads
    `html_id` then `author_id`; AT-SPI and macOS read `author_id`) and are correct; egui does not set `author_id`
    itself, so the host sets it.
13. **Tree order was assumed to be display order.**  Positions, orders and reading order all use tree order, and
    nothing checked that an absolute frame lists nodes in the order it draws them.  Changed: 3.3 states the rule and
    `addresses --order` reports violations (section 10).
14. **The generator's input model had holes.**  Key bindings outside menus are invisible to a dump-only generator,
    drag-and-drop between nodes has no std.app event, and the dump lacked the hit area.  Changed: 8.4 states what the
    generator needs and has, `hit=` in the dump, Q12 (declared bindings) and the drag gap.
15. **Q4 overstated what literal names give.**  The build gives the set of names, not the set of paths.  Changed: Q4's
    reasoning corrected; 8.4 says the generator works from dumps.
16. **The dump claim "as today" hid a change of source.**  Today's `dump_view` is a function of the node list with no
    layout, host state or title.  Changed: 7.1 says version 2 is written by the session from the laid-out frame, and
    adds the `title`, `focus`, `busy` and `choice` headers (a scenario that checks the window title had no source).
17. **Duplicate refusal in shipped builds.**  Q6 did not say that a data-made duplicate freezes a user's view.
    Sharpened with that cost and a middle option (d); left to the owner.
18. **The acceptance criterion "build refuses a duplicate address" cannot be met literally.**  Added Q14 instead of
    reinterpreting it silently.
19. **Assistive activations reported as `Keyboard`.**  Added Q13.  The claim that the shim drops AccessKit requests
    during a drive was checked (`shim.rs`) and is correct; the doc now also says they are unrecorded in a live session.
20. **Smaller corrections.**  `name(..)` was used but not defined (4.2 defines it and allows passing a `Name`
    parameter); data-driven strips under literal names get one name and a key (4.2); canvas snapshot file names are
    made file-safe (7.3); KeyNum digits bounded (3.2).
