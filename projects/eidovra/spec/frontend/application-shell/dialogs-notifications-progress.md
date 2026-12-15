# Modal dialogs, notifications and progress

Owner: UI. Requirements `REQ-UI-070` to `REQ-UI-073` and `REQ-UI-080` to `REQ-UI-083`. Decision: ADR-0972 (modal and notification state are UI state; expiry is
computed from the last explicit Tick). Commands: `cmd:ui.modal_open`, `cmd:ui.modal_close`, `cmd:ui.notify_post`,
`cmd:ui.notify_dismiss` (commands-queries.md §1). Job commands are ARCH's (`cmd:job.cancel`, `qry:job.list`).

## 1. Modal stack

### 1.1 States

```
NoModal --cmd:ui.modal_open--> Top(m1) [stack = [m1]]
Top(m) --cmd:ui.modal_open(m2)--> Top(m2) [stack = [..., m, m2]]     while stack length < MODAL_MAX_STACK
Top(m) --cmd:ui.modal_close(m, outcome)--> Top(m') or NoModal        m' is the new top, its focus is restored
Top(m) --Escape--> cmd:ui.modal_close(m, Cancel)
```

- The stack is `UiState::modals`, bottom first. Only the top modal is interactive; the layers below are inert (no pointer or keyboard
  input reaches them).
- `cmd:ui.modal_open` with a full stack (4 modals) returns `err:ui.modal_stack_full`.
- `cmd:ui.modal_close` names the modal it closes; if that id is not the top modal, the call is refused with `err:ui.modal_not_open`
  (closing a lower modal requires closing the modals above it first).
- Closing a modal sets the focus to its `return_focus` if that region still exists, else to the first region in focus order.

### 1.2 Focus trap and keys

- Focus cycles through the modal's controls with `Tab` and `Shift+Tab`, wrapping inside the modal.
- `Enter` activates the default button (Confirm: the non-destructive primary button; forms: the Submit button).
- `Escape` closes with `Cancel`.
- While a modal is open, the palette cannot open (command-palette.md §1), the global shortcuts of focus-and-keyboard.md §5 are
  suspended except `Escape`, and menus cannot open.

### 1.3 Sizes and placement

Centred on the workspace, width by kind (points): Confirm 420, SequenceConfirm 420, About 420, NewProject 520, NewDocument 520, LayoutImport 520,
ParameterForm 520, KeyboardShortcuts 640, AgentAccess 640, WorkspaceManager 640, Preferences 720, ExportProfiles 720, KeymapEditor 760.
Height is the content height, capped at 80 % of the workspace height; content scrolls beyond the cap. A modal's backdrop is 40 % black
(DS scrim token) and blocks pointer input to the workspace.

### 1.4 Confirm modal

- Layout: title (`ConfirmSpec.title`, 15 points semibold), body text, optional detail list (`detail_items`, scrollable at 8 rows), buttons right-aligned.
- Buttons: the default choice is the non-destructive primary; a destructive choice is drawn with the destructive token and is never the default.
- Outcomes: the button's `ModalOutcome` (`Confirm`, `Cancel`, or `Action(label)` for extra buttons; at most 3 buttons in total).

### 1.5 Sequence confirmation modal (`ui:modal.sequence_confirm`, REQ-ASE-819)

After the user picks a PNG file in `ui:menu.file.open` or `ui:menu.file.import_sprite`, the shell calls `qry:sprite.sequence` for it. When `names` has at least 2 entries it opens a
`SequenceConfirm` modal with `cmd:ui.modal_open`; with fewer entries no modal opens and the file is imported alone with `cmd:sprite.import`. The modal shows the text
`Load N files as one sprite?` (`N` the count), the first and the last file name on two lines, and two buttons. Its elements:

| ID | Control | Effect |
|---|---|---|
| `ui:modal.sequence_confirm` | The modal; focus order: Yes, No; `Enter` activates Yes only when Yes has focus, and the initial focus is on Yes | closing it with `Escape`, the close box or a click on the backdrop is the same as No |
| `ui:modal.sequence_confirm.yes` | Button `Yes` | `cmd:ui.modal_close { outcome: Confirm }`, then one `cmd:sprite.import_sequence` with the staged files in series order |
| `ui:modal.sequence_confirm.no` | Button `No` | `cmd:ui.modal_close { outcome: Cancel }`, then one `cmd:sprite.import` for the picked file alone |

**Text table: ui:modal.sequence_confirm.**

| # | When | Template | Plural | Ref |
|---|---|---|---|---|
| 1 | `true` | `"Load {count} files as one sprite?"` | `-` | `REQ-UI-143` |

`{count}` is the number of entries of `names` in the result of `qry:sprite.sequence`. The modal opens only when that count is at least 2 (REQ-UI-143), so the singular form never appears and the template has no plural placeholder. The first and the last file name are shown on the two lines below the text and are not part of this template.

Closing is No (REQ-ASE-819). Exactly one of the two import commands is issued after the modal closes, and none is issued while the modal is open. Programmatic callers (MCP, SDK) never see the modal.

#### REQ-UI-143 — The series confirmation chooses between two import commands

- **Statement:** A picked PNG whose series has at least 2 files opens the sequence confirmation, Yes issues `cmd:sprite.import_sequence`, and No, `Escape` or any other close issues `cmd:sprite.import`.
- **Priority:** must

##### AC-UI-143.1 — Outcomes

- **Criterion:** For a series of 3 files, the modal text names 3, the first and the last name; Yes issues exactly 1 `cmd:sprite.import_sequence` with 3 files, and No, `Escape`, the backdrop click and the close box each issue exactly 1 `cmd:sprite.import` with the picked file, with 0 deviations over the 5 closing paths; a picked file with a series of 1 opens no modal.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [sprite_sequence(files(3)), picked_file(series_of(1))].
do := [click("ui:modal.sequence_confirm.yes"), click("ui:modal.sequence_confirm.no"), key("Escape"), click_backdrop(), click_close_box()].
expect := [modal_text_count == 3, modal_shows_first_and_last_name == true, yes_import_sequence_count == 1, yes_import_sequence_files == 3, import_count_per_path(no, escape, backdrop, close_box) == [1, 1, 1, 1], deviations_over_closing_paths == 0, single_file_series_opens_modal == false].
```

## 2. Notifications

### 2.1 Levels and durations

| Level | Visible duration | Sticky | Icon token |
|---|---|---|---|
| `Info` | 4000 ms | no | info |
| `Success` | 3000 ms | no | success |
| `Warning` | 8000 ms | no | warning |
| `Error` | none | yes | error |
| `Progress` | none | yes, until its job ends | progress (derived, §4) |

Durations are the `expires_at` values assigned at post time for `Info`, `Success` and `Warning`:
`expires_at = base + duration`, where `base = UiState::clock_seen`, the last `Tick` time the shell has applied (ADR-0972). No wall clock and
no `issued_at` enter this value; `issued_at` is stored only as the metadata `created_at`. When `clock_seen` is `None` (no `Tick` has been
applied), the notification is posted with `expires_at = None` and stays until dismissed or replaced. The boundary submits the first `Tick`
before it posts any start-up notification, so this case does not arise in the application; it is specified so that replays agree.
Visibility uses the explicit `now` of ADR-0972: a toast is visible when `expires_at` is absent or `now < expires_at`, with `now` the last Tick time.

### 2.2 Posting

`cmd:ui.notify_post` appends a `Notification`. Rules, in order:

1. `message` must be 1 to 512 bytes with no Unicode control characters; `detail`, when present, at most 2048 bytes; `err:ui.notification_invalid` otherwise.
2. `dedupe_key`: if a notification with the same key is in the list, it is removed and the new one is appended with `repeat = old.repeat + 1`
   and a fresh `expires_at`. The id is new.
3. Otherwise `id = next_notification_id`, `next_notification_id += 1`, `repeat = 1`.
4. Append. If the list length exceeds `NOTIFICATION_MAX = 64`, remove the oldest notification that is not `Error` or `Progress`; if none exists,
   remove the oldest.
5. Expired notifications are removed from the list during this command (the only place where expiry changes state).

### 2.3 Stacking and visibility

- Visible toasts are the last `TOAST_MAX_VISIBLE = 4` non-expired notifications of the list, drawn in the bottom-right corner of the workspace,
  inset 16 points from the workspace edges, newest at the bottom, with `TOAST_GAP = 8` points between toasts and width `TOAST_WIDTH = 360`.
- Toast height: 48 points minimum, grows with the message to a maximum of 160 points; text beyond that is truncated with an ellipsis and the
  full text is in the detail.
- A notification beyond the visible four is still in the list and appears when a toast leaves.
- Dismiss: the `×` button issues `cmd:ui.notify_dismiss`. The action button of a notification issues its `NotificationAction.command` (with
  `arguments_json` decoded as the command's payload) and then dismisses the notification.
- Notifications do not take keyboard focus. A `Error` toast is announced to assistive technology once when posted (accessibility/).

### 2.4 Effects

`Effect::Notify(Notification)` from any transition is executed by the boundary, which submits `cmd:ui.notify_post` with the same payload.
This is the only path into the list, so a replay of the command log reproduces the list.

## 3. Common message rules

- Messages are English, one sentence, ending with a full stop, with no code identifiers except where the user needs one (a file name).
- Error messages come from the failing command's `CommandError.message`; the shell does not reword them.
- Clipboard notice (DEF-UI-R2-400). When a copy-family or cut command returns `ClipboardInfo.system_write_requested = false`
  (`editor/pixel-editor/selection/clipboard.md` section 5.1: the image is kept on the internal clipboard only, because its sides exceed
  4096), the shell posts one `Info` notification (section 2.1, non-sticky, 4000 ms) with the text `Kept in Eidovra only: the image
  is too large for the system clipboard.` It is posted after the command's success, does not block, and is not a modal. The result
  of a successful command with `system_write_requested = true` posts no notice.

## 4. Progress reporting

### 4.1 Sources

Job state is ARCH's: `JobStatus` (Queued, Running, Done, Failed, Cancelled) and `Progress { done, total }` (total 0 is unknown), read through
`qry:job.list`. The shell adds no job state of its own.

### 4.2 Presentation

- Status bar: the `ui:statusbar.jobs` segment shows the running job count and, when exactly one job runs with a known total, its percentage
  and a 96 × 6 point bar (panel-registry.md §3).
- The running time of a job is read from one field: `JobRecord.running_since: Option<Timestamp>`, which ARCH sets in the transition that moves
  the job to `Running` (rule L2 of state-model.md: the `cmd:job.progress` that starts the job, with the time of its envelope `issued_at`) and which
  `qry:job.list` returns (state-model.md `JobRecord`, effects-jobs.md rule L2, queries.md; ADR-0094, ADR-0022 item 6). `running_since` is `None` while the job is `Queued`. A job whose `status` is `Running`,
  whose `show_progress` flag (ARCH) is set and for which `now - running_since >= 1000` ms (inclusive; `now` is the explicit time of ADR-0972)
  produces a derived `Progress` toast: title = the job's display name, body = `done / total` or `Working…` when unknown, a cancel button issuing
  `cmd:job.cancel`. The toast is derived in the view model from `qry:job.list` and `now`; it is not stored in `UiState`. When the job is no longer
  running, the toast disappears.
- `ui:panel.jobs` lists every job of the session with status, progress, the owner namespace, and a cancel button for `Queued` and `Running` jobs.
- A `Failed` job posts an `Error` notification through the owner's `Effect::Notify` with the job's error message; a `Cancelled` job posts an `Info`
  notification `<name> was cancelled.` only when the job's `show_progress` flag is set.

### 4.3 Cancellation

Cancel issues `cmd:job.cancel { job }` (ARCH). The state becomes `Cancelled` when the job's pending steps are discarded (effects-jobs.md). The
toast disappears on the next frame after `qry:job.list` reports the status.

## 5. Requirements

### REQ-UI-070 — Modal stack is bounded and ordered

- **Statement:** The modal stack holds at most four modals, the top one is the only interactive one, and closing requires the top modal.
- **Priority:** must

#### AC-UI-070.1 — Stack bound

- **Criterion:** Opening 5 modals in sequence yields `err:ui.modal_stack_full` on the fifth and a stack of 4, in 100 % of 200 randomised open and close sequences the length never exceeds 4.
- **Verification:** property
- **Class:** exact

```formal
statement := holds(cmd:ui.modal_open(ui.state_with_modals(limit.ui_shell_modal_stack_max), Confirm()) == Err("ui.modal_stack_full") and ui.modal_stack_len(ui.state_with_modals(limit.ui_shell_modal_stack_max)) == 4) & all(Q, modal_open_close_sequence, holds(ui.stack_len(ui.run_sequence(Q)) =< limit.ui_shell_modal_stack_max)).
evidence := [concrete, sampled(gen.ModalOpenCloseSequence, 200)].
```

#### AC-UI-070.2 — Close order

- **Criterion:** Closing a non-top modal returns `err:ui.modal_not_open` and leaves the stack unchanged, in 100 % of 200 attempts.
- **Verification:** unit
- **Class:** exact

```formal
statement := all(A, non_top_close_attempt, holds(ui.is_non_top(ui.attempt_modal(A), ui.attempt_state(A))) => holds(cmd:ui.modal_close(ui.attempt_state(A), ui.attempt_modal(A)) == Err("ui.modal_not_open") and ui.modals_after_close(A) == ui.modals_of(ui.attempt_state(A)))).
evidence := sampled(gen.NonTopModalClose, 200).
```

### REQ-UI-071 — Modal focus trap and keys

- **Statement:** Focus stays inside the top modal, `Enter` activates the default button, and `Escape` cancels.
- **Priority:** must

#### AC-UI-071.1 — Trap

- **Criterion:** In a modal with 5 focusable controls, 100 `Tab` presses visit only those controls in order and wrap, with 0 focus leaks to the workspace.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [modal(focusable_controls(5))].
do := [press("Tab", 100)].
expect := [visited_only_modal_controls == true, visited_in_order == true, wraps_at_end == true, focus_leaks_to_workspace == 0].
```

### REQ-UI-072 — Modal result is reported exactly once

- **Statement:** Each modal closes with exactly one `ModalOutcome`, and the boundary issues the follow-up command for the outcome as its own envelope.
- **Priority:** must

#### AC-UI-072.1 — One outcome

- **Criterion:** For 300 scripted confirm, cancel and action outcomes, each modal emits one `cmd:ui.modal_close` and each follow-up envelope is submitted once, with 0 duplicates.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [scripted_outcomes(300, [confirm(), cancel(), action()])].
expect := [modal_close_count_per_modal == 1, follow_up_submissions_per_envelope == 1, duplicates == 0].
```

### REQ-UI-073 — Modal sizes

- **Statement:** Each modal kind has the width of §1.3 and is centred, with its height capped at 80 % of the workspace.
- **Priority:** should

#### AC-UI-073.1 — Size table

- **Criterion:** For each of the 12 modal kinds at 3 workspace sizes, the modal's width equals the table value in points and its height is at most 80 % of the workspace height, with 0 exceptions.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [modal_kinds(12), workspace_sizes(3)].
do := [open_modal(kind, workspace_size)].
golden := modal_size_table(section_1_3).
tolerance := exact.
expect := [modal_width == table_width(kind), modal_height =< 0.8 * workspace_height].
```

### REQ-UI-080 — Notification durations and expiry

- **Statement:** A notification is visible exactly while `expires_at` is absent or later than `now`, and durations are those of §2.1.
- **Priority:** must

#### AC-UI-080.1 — Visibility function

- **Criterion:** For 10 000 random (level, `clock_seen` at post, `now`) triples with `clock_seen` set, the visibility equals `expires_at.is_none() || now < expires_at` with `expires_at = clock_seen + duration(level)` for non-sticky levels, and the posted `expires_at` is `None` in every triple where `clock_seen` is `None`, with 0 exceptions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(T, notification_timing_case, holds(ui.clock_seen_is_set(T)) => holds(ui.visible_at(T) == (ui.expires_of(T) == None() or ui.now_of(T) < ui.expires_value(T)) and (ui.is_sticky(level_of(T)) or ui.expires_of(T) == Some(ui.clock_value(T) + ui.notif_duration(level_of(T)))))) & all(T, notification_timing_case, holds(ui.clock_seen_is_set(T) == false) => holds(ui.expires_of(T) == None())).
evidence := [sampled(gen.NotificationTiming, 10000), sampled(gen.NotificationTiming, 10000)].
```

#### AC-UI-080.2 — Expiry bounded lag

- **Criterion:** Under the boundary's timer, an expired `Info` toast is no longer drawn at most 100 ms after its `expires_at` in 100 % of 50 timed runs, with the timer delivering ticks at the scheduled time.
- **Verification:** integration
- **Class:** approximate

```test
kind := integration.
given := [boundary_timer(scheduled_ticks), info_toast(expires_at)].
do := [run_timed_runs(50), deliver_ticks_at_scheduled_time()].
expect := [max_lag_ms_over_runs =< 100, runs_within_100_ms == 50].
```

### REQ-UI-081 — Stacking, dedupe and limits

- **Statement:** At most four toasts are visible, placed as §2.3 states, duplicates by `dedupe_key` replace the earlier entry with a count, and the list never exceeds 64.
- **Priority:** must

#### AC-UI-081.1 — Visible set and placement

- **Criterion:** With 7 posted notifications, exactly the last 4 non-expired are drawn, bottom-right, 16 points inset and 8 points apart, at 3 window sizes, with 0 differences in the golden set.
- **Verification:** golden-image
- **Class:** exact

```test
kind := golden_image.
given := [posted_notifications(7), window_sizes(3)].
do := [post_notifications(7), render_toasts()].
golden := golden_set(toast_layout).
tolerance := exact.
expect := [drawn_toasts == last_non_expired(4), placement == bottom_right, inset_points == 16, gap_points == 8].
```

#### AC-UI-081.2 — Dedupe and bound

- **Criterion:** Posting the same `dedupe_key` 10 times leaves one notification with `repeat == 10`; posting 100 distinct notifications leaves 64, with no `Error` or `Progress` removed while another candidate exists.
- **Verification:** unit
- **Class:** exact

```formal
statement := holds(ui.repeat_of_only_notification(ui.after_posts_with_dedupe_key(10)) == 10 and ui.notification_count(ui.after_posts_with_dedupe_key(10)) == 1)
    & all(Q, ui.distinct_post_run, holds(array.len(ui.notifications_after(Q)) == limit.ui_shell_notification_max and array.all(ui.removals(Q), X => (\+ ui.removal_candidate_exists(X)) or (ui.level_of_removed(X) \== Error() and ui.level_of_removed(X) \== Progress())))).
evidence := [concrete, universal].
```

### REQ-UI-082 — Progress is presented from job state

- **Statement:** Job progress appears in the status bar, in `ui:panel.jobs`, and as derived progress toasts, all computed from `qry:job.list` and `now`.
- **Priority:** must

#### AC-UI-082.1 — Progress toast rule

- **Criterion:** For 500 scripted job timelines (queued, started at a recorded `running_since`, finished, failed or cancelled, with `show_progress` set or not) and every `now` in them, a progress toast is drawn if and only if `status` is `Running`, `show_progress` is set and `now - running_since >= 1000` ms, so a job started at `running_since = t` has no toast at `now = t + 999` and one at `now = t + 1000`, and a job whose `running_since` is `None` never has one, with 0 exceptions.
- **Verification:** replay
- **Class:** exact

```test
kind := replay.
given := [scripted_job_timelines(500), job_states([queued, started_at_recorded_running_since, finished, failed, cancelled]), show_progress([set, unset])].
expect := [toast_drawn == (status == Running() and show_progress and now - running_since >= 1000), toast_at(running_since + 999) == false, toast_at(running_since + 1000) == true, toast_when_running_since_none == false, exceptions == 0].
```

### REQ-UI-083 — Cancel from progress

- **Statement:** Cancelling from the toast or the jobs panel issues `cmd:job.cancel` and the job's progress disappears after the status reports `Cancelled`.
- **Priority:** must

#### AC-UI-083.1 — Cancel path

- **Criterion:** For 100 scripted cancels of running jobs, each issues one `cmd:job.cancel` and the progress is gone on the first frame after the status changes, in 100 % of cases.
- **Verification:** ui-interaction
- **Class:** exact

```test
kind := ui_interaction.
given := [running_jobs(100)].
do := [for_each_of(100, cancel_from_toast_or_panel(running_job))].
expect := [cancel_job_cmd_per_cancel == 1, progress_gone_on_first_frame_after_status == true, cases_passing == 100].
```
