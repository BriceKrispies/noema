# Application shell: tests of the remaining acceptance criteria

Owner: UI. Continuation of [testing.md](testing.md) §3. Each test below names the acceptance criteria it verifies (AC-VER-023.3: every criterion
is named by a TEST) and one method of `traceability/identifiers.md` §5. The strategy of testing.md applies: the pure functions are checked by agreement with Noema's
reference machine (ADR-0015), and the ui-interaction harness is run by VER. Identifiers TEST-UI-139 to TEST-UI-168 are defined here.

## 1. Command palette and dialogs

### TEST-UI-139 — Palette transition table and modal block

- **Verifies:** AC-UI-060.1, AC-UI-060.2
- **Method:** exhaustive
- **Procedure:** Apply each of the 14 (state, input) rows of command-palette.md §1 and compare the resulting state and effect with the table. Then open each of the 12 `ModalKind` values in turn, send `cmd:ui.palette_open` and check `err:ui.palette_blocked_by_modal` and a byte-equal `UiState`.

### TEST-UI-140 — Every registry command is reachable from the palette

- **Verifies:** AC-UI-064.1
- **Method:** integration
- **Procedure:** For each command of the registry, run `qry:ui.palette_search` with its identifier, check that the command is in the result, run the result, and compare the envelope with the one of the menu row or MCP call of the same command (or the parameter form when arguments are needed). Expect 0 differences.

### TEST-UI-141 — Palette search time

- **Verifies:** AC-UI-065.1
- **Method:** perf-regression
- **Procedure:** On the reference native host, run 500 generated queries of 1 to 8 tokens against 1500 entries and record the p95 and p99 of `qry:ui.palette_search`; fail above 2.0 ms and 4.0 ms.

### TEST-UI-142 — Modal stack bound and close order

- **Verifies:** AC-UI-070.1, AC-UI-070.2
- **Method:** property
- **Procedure:** Run 200 generated open and close sequences. After each step check that the stack length is at most 4 and that a fifth open returns `err:ui.modal_stack_full`. For 200 attempts to close a modal that is not on top, check `err:ui.modal_not_open` and an unchanged stack.

### TEST-UI-143 — Modal focus trap and single outcome

- **Verifies:** AC-UI-071.1, AC-UI-072.1
- **Method:** ui-interaction
- **Procedure:** In a modal with 5 focusable controls press `Tab` 100 times and check that focus visits only those controls, in order, wrapping, with 0 focus leaks. Then script 300 confirm, cancel and action outcomes and check one `cmd:ui.modal_close` per modal and each follow-up envelope submitted once.

### TEST-UI-144 — Notification visibility, dedupe and bound

- **Verifies:** AC-UI-080.1, AC-UI-081.2
- **Method:** property
- **Procedure:** For 10 000 generated (level, `clock_seen`, `now`) triples compare the visibility with `expires_at.is_none() || now < expires_at`, and check `expires_at == None` whenever `clock_seen` is `None`. Post one `dedupe_key` 10 times and check one notification with `repeat == 10`; post 100 distinct notifications and check 64 remain with no `Error` or `Progress` removed while another candidate exists.

### TEST-UI-145 — Progress toast rule and cancel path

- **Verifies:** AC-UI-082.1, AC-UI-083.1
- **Method:** replay
- **Procedure:** Replay 500 job timelines (queued, `running_since` recorded, finished, failed or cancelled; `show_progress` set or not) and check that a progress toast is drawn exactly when `status` is `Running`, `show_progress` is set and `now - running_since >= 1000` ms, including at `running_since + 999` and `+ 1000` and for `running_since == None`. Replay 100 cancels and check one `cmd:job.cancel` each and no toast on the first frame after the status changes.

## 2. Docking, documents and fullscreen

### TEST-UI-146 — Tab overflow list and keyboard navigation

- **Verifies:** AC-UI-033.1, AC-UI-033.2
- **Method:** ui-interaction
- **Procedure:** Build a group of 32 tabs at a 240-point strip, check the overflow list holds 32 entries in tree order and that activating entry k makes tab k active for every k. In a focused group of 5 tabs press ArrowRight, ArrowLeft, Home and End from every starting active index and check that only `UiTransient.tab_focus` moves, that `TabGroup::active` is unchanged and that 0 commands are issued; then press Enter or Space and check one `cmd:workspace.select_tab` for the focused index, and press `Ctrl+Tab` and `Ctrl+Shift+Tab` and check one `cmd:workspace.select_tab` each with wrap-around.

### TEST-UI-147 — Rectangle clamp and floating z order

- **Verifies:** AC-UI-034.1, AC-UI-034.2
- **Method:** property
- **Procedure:** For 100 000 generated rectangles within ±100 000 points check that `clamp_rect(r)` satisfies docking.md §7.1 and that `clamp_rect(clamp_rect(r)) == clamp_rect(r)`. For a set of 16 floating windows activate each in turn and check that it is last in `floating` and that the others keep their relative order.

### TEST-UI-148 — Collapsed strip size and expansion

- **Verifies:** AC-UI-035.1, AC-UI-035.2, AC-UI-035.3
- **Method:** property
- **Procedure:** Collapse a group in vertical and horizontal parents of every extent the allocation of docking.md §5.2 can produce and check extents of 24 and 40 points. For 1000 generated trees collapse then expand a group and check the split `size` equals the value before collapsing. For 100 generated layouts with rails drive the open, second click, Escape, replacement and the four clearing commands of AC-UI-035.3 and check the state, focus and shown overlay after each.

### TEST-UI-149 — Closed-slot memory and focus after panel close

- **Verifies:** AC-UI-036.2, AC-UI-037.1
- **Method:** property
- **Procedure:** Close 100 different panels and check that `closed` holds exactly the 64 most recent closures. Close the focused panel at every position of a 3-tab group next to a split, of a one-tab group and of the last panel of the workspace, and check the focus target of AC-UI-037.1 in each case.

### TEST-UI-150 — Document reconcile is exact and idempotent

- **Verifies:** AC-UI-038.1
- **Method:** property
- **Procedure:** For 10 000 generated trees and open lists check that the document tabs of `reconcile_documents(t, open, g)` equal `open` as a set without duplicates, that applying it twice equals applying it once, and that non-document tabs are unchanged.

### TEST-UI-151 — Document tabs follow the open set and the session

- **Verifies:** AC-UI-040.1, AC-UI-040.2
- **Method:** property
- **Procedure:** For 500 generated states of 1 to 6 open documents with random dirty flags check the tab set against the open set and the dirty marker of each title. Run 200 random activate, open and close sequences through the ordered command list of documents-and-fullscreen.md §1 and check after each user action that the active tab's document equals `SessionState.active_document`.

### TEST-UI-152 — Document close never loses edits silently

- **Verifies:** AC-UI-041.1, AC-UI-041.2
- **Method:** ui-interaction
- **Procedure:** For each close path of documents-and-fullscreen.md §3.1 (tab, menu, palette, `Mod+Alt+W`) run 20 scripted closes of a dirty document and check removal only after `Save` or `Discard`. For 300 generated layouts check the activated tab after a close: right neighbour, else left neighbour, else the first document tab in tree order.

### TEST-UI-153 — Fullscreen transition table and host sync

- **Verifies:** AC-UI-042.1, AC-UI-044.1
- **Method:** replay
- **Procedure:** Apply each of the 12 cells of the 3 by 4 table of documents-and-fullscreen.md §4.2 and check the mode, then every host exit while the mode is not `Window` and check an unchanged mode. Replay 100 host events (OS exit, browser `fullscreenchange`, MCP state change) and check that the mode and the host fullscreen state agree after each.

## 3. Focus, keyboard and menus

### TEST-UI-154 — Region cycle and key priority matrix

- **Verifies:** AC-UI-091.1, AC-UI-092.1
- **Method:** ui-interaction
- **Procedure:** For 50 generated layouts press `F6` once per region and check the return to the starting region through the order of focus-and-keyboard.md §2, then `Shift+F6` for the reverse order. Send each of the 6 key classes to each of the 8 steps of §4 (48 cells) and check the receiving handler.

### TEST-UI-155 — Text-field suppression, focus ring and composition

- **Verifies:** AC-UI-094.1, AC-UI-095.1, AC-UI-096.1
- **Method:** ui-interaction
- **Procedure:** With a text field focused, send 26 letters, 10 digits, 12 F-keys, `Mod+Z`, `Mod+C` and `Mod+V` over 200 trials and check that no shell command is issued. Run 200 generated pointer and keyboard sequences and check `UiState.keyboard_modality` and the ring after each step. Run 50 scripted compositions with shortcut-like keys and check no shortcut command and one delivery of the committed text.

### TEST-UI-156 — Menu check marks, generated rows and disabled rows

- **Verifies:** AC-UI-022.1, AC-UI-026.1, AC-UI-027.1
- **Method:** property
- **Procedure:** For 5000 generated `MenuContext` values compare each toggle row's check mark with its checked predicate and check that no other row shows one. For 200 generated registries and workspace, tool and panel sets compare the generated rows with the source lists in order. Over 300 scripted runs activate every disabled row and check that no command is issued and the tooltip holds the reason text.

### TEST-UI-157 — Browser profile has no reserved chord

- **Verifies:** AC-UI-025.1
- **Method:** unit
- **Procedure:** Intersect the chords of `KeymapProfile::Browser` with the reserved list of platforms/browser-host.md §9.1 (expect the empty set) and check that each alternative of menus-predicates.md §4.2 is bound to its command.

### TEST-UI-158 — Agent grants are revoked from the menu and the panel

- **Verifies:** AC-UI-141.1, AC-UI-141.2, AC-UI-141.3
- **Method:** ui-interaction
- **Procedure:** For 100 sessions with an agent holding 1 to 8 grants activate `ui:menu.tools.agent_revoke_all`, check the revoking commands and that the agent's next call returns `err:permission.denied`. For 100 sessions with 2 to 8 grants revoke one grant by `ui:menu.tools.agent_revoke` and by the per-row Revoke of `ui:panel.agent_permissions` and check one `cmd:permission.revoke` with that actor, capability and scope and the other grants unchanged.

## 4. Panel registry, view models and coverage

### TEST-UI-159 — Panel registry closure and placement

- **Verifies:** AC-UI-120.1, AC-UI-121.1, AC-UI-121.2, AC-UI-124.1
- **Method:** static-analysis
- **Procedure:** Scan all frontend documents for `ui:panel.*` identifiers and check each is a row of panel-registry.md §1 and each row is referenced. Open each of the 114 dockable panels with no remembered slot in a layout with left, right and bottom groups and check the default side. Check `cmd:panel.open { panel: viewport }` returns `err:panel.not_dockable` with an unchanged tree. Resolve the 37 row references of §4 against the menu table.

### TEST-UI-160 — Status bar segments and panel control mapping

- **Verifies:** AC-UI-122.1, AC-UI-123.1
- **Method:** unit
- **Procedure:** For a 500-state corpus compare the segments of `qry:ui.status_bar` with panel-registry.md §2, omitted only when empty. Activate each control of §3.2 with 10 values and check the command and payload (80 activations).

### TEST-UI-161 — Every shell invariant has a test

- **Verifies:** AC-UI-102.1
- **Method:** static-analysis
- **Procedure:** Collect the `Verifies` fields of all TEST-UI tests of testing.md and this file and check that each of INV-UI-001 to INV-UI-009 is named at least once.

### TEST-UI-162 — View functions are total and disabled rows give reasons

- **Verifies:** AC-UI-110.2, AC-UI-111.2
- **Method:** property
- **Procedure:** Call every `view_*` function on the 10 000 generated states of TEST-UI-122 and check 0 panics. For each disabled predicate of menus-predicates.md §2 check a non-empty reason from the reason table or the predicate-name rule.

## 5. Window, chrome and workspaces

### TEST-UI-163 — Title, decorations, context bar and context menus

- **Verifies:** AC-UI-010.1, AC-UI-012.1, AC-UI-014.1, AC-UI-016.1, AC-UI-016.2
- **Method:** unit
- **Procedure:** Compute the title for the four project states of AC-UI-010.1. Over 8 window sizes check `decorations = true` and 0 chrome regions above the menu bar. For 40 generated states check the context bar height 32 or 0. Check every row of each `ui:context.*` table is a `ui:menu.*` row. Open a context menu at the 4 workspace corners for each size from 1024 × 640 to 2560 × 1440 and check it is inside the workspace.

### TEST-UI-164 — Native and browser chrome agree

- **Verifies:** AC-UI-011.1, AC-UI-011.2, AC-UI-011.3, AC-UI-140.1
- **Method:** integration
- **Procedure:** For 8 window sizes from 1024 × 640 to 2560 × 1440 compare the chrome regions of the native and browser builds. Run 200 state sequences in the browser harness and check the unload prompt is registered exactly when `project_dirty`. At 900 × 600 CSS pixels check scrolling on both axes, a 1024 × 640 canvas, the rectangles of the 1024 × 640 case and a click reaching a panel control. Enumerate menu rows, shell commands and chrome regions on both hosts and check every difference is in the list of window-and-chrome.md.

### TEST-UI-165 — Menu bar keyboard operation

- **Verifies:** AC-UI-013.2
- **Method:** ui-interaction
- **Procedure:** For each of the 18 top-level menus run the sequence `F10`, `ArrowRight` to the menu, `ArrowDown` to the second enabled row, `Enter`, then `Escape` once per open level, and check the submenu opens, one level closes per press and no command is issued.

### TEST-UI-166 — Default workspace, one document group, no panel closed by a switch

- **Verifies:** AC-UI-050.2, AC-UI-050.3, AC-UI-051.1
- **Method:** property
- **Procedure:** Start 20 sessions on a fresh preference document and check `ui:ws.pixel_edit` and its layout. In each of the <!--n:defs:ui:ws.!ui:ws.user-->15 presets check exactly one group holds `ui:panel.viewport` and that `reconcile_documents` with 3 open documents places 3 tabs there. Run 200 switch sequences over the 15 workspaces and check the open panel set is unchanged by every switch.

### TEST-UI-167 — Layout persistence round trip, coalescing and fallback

- **Verifies:** AC-UI-052.1, AC-UI-052.2, AC-UI-054.1
- **Method:** round-trip
- **Procedure:** For 500 generated preference states check `read(write(p)) == p` after the rounding of docking.md §11. Replay 50 timed runs of 1000 layout changes in 1 second and check at most 3 writes and a last write equal to the final state. For each of the 5 file states of workspaces-presets.md §5.3 check the default start, one notification and an unchanged file count except the corrupt-file rename.

### TEST-UI-168 — Reset to preset and strict layout import

- **Verifies:** AC-UI-053.1, AC-UI-055.1
- **Method:** unit
- **Procedure:** After 100 generated edits to each built-in workspace check `cmd:workspace.reset_layout` yields `preset(id)`, and that reset of a user id returns `err:workspace.not_builtin`. Import 300 malformed layout files (unknown fields, wrong format string, schema other than 1, duplicate panel ids, depth over 24) and check the §6.3 error each time with no state change.
