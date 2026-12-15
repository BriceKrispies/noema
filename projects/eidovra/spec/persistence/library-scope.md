# Library scope and branch isolation

Owner: PER. Contract basis: contracts §3 (state layers; `ProjectState` is not per branch), §9.2 (`Libraries` and its entry
types are owned by DATA and the entry owners); rulings R6.11 and R10; ADR-0867 (branch binding per actor); ADR-0873 (this
decision); `revisions-branches.md` §3 and §6 (revisions, checkout); `mcp/agent-sessions.md` (agent isolation, REQ-MCP-040).

## 1. Rule

1. **Libraries are project scope.** The `Libraries` of a project (`data-model/project-document.md`: palettes, materials,
   brushes, generators, colour ramps, patterns) belong to the project, not to any document value. Every document and every
   branch reads the same entries. A branch cannot hold its own copy, and checkout never moves a library entry
   (`revisions-branches.md` §6).
2. **Every actor changes library entries under its grants.** A library command is authorized like any other command: the actor
   needs the command's `Write` grant at project scope (the library target is project scope, `project_of_library` in
   `target-resolution.md` §2), and the profiles of `security/grants.md` decide who holds it, agents included (ADR-1560, which
   replaces ADR-0873). A library change is not isolated by a document branch: it is one value for the whole project and every actor
   and branch sees it at its next command (rule 5). An actor without the grant is refused by the authorization step with
   `err:permission.denied`, and an identifier that no project holds gives the same answer. A dry run returns what execute would return
   (ADR-0111).
3. **Accepted library commands write the project branch and are undoable.** An accepted library command records one revision of kind
   `Edit` whose `moved` list names the `project` branch, with `parents` the previous head of that branch, `pre_root` the project root
   before the command and `root` the root after it (`revisions-branches.md` §3). It moves no document branch. A library command is
   class `ProjectEdit` (`history-undo.md` §2.1): the revision has `undoable = true`, and `history.undo` with `document: null` restores
   the entry it listed, refused with `err:history.project_conflict` when another actor changed the same entry since (H9).
4. **A document-specific variant uses a document-scoped carrier, named by the owner of the value.** When one document needs a
   value that differs from the shared entry (for example a stripe duty of one material), the change is carried by something
   that lives in the document, such as an override or a generator instance parameter. PER does not choose the carrier. The
   owner of the value names it: ART for patterns and materials, SYN for generator parameters, EDIT for overrides. Until an
   owner names one, an agent cannot make that change.
5. **Human library changes reach agents at their next command.** Agents read the project state at the time of each command, so
   an accepted human library change is visible to them. That follows from the entries being project scope.
[checks: PC-C4-34, AC-PER-674.1, AC-PER-674.2, AC-PER-118.3, AC-PER-118.4, AC-PER-118.5, AC-PER-674.3, AC-PER-674.4]

## 2. Commands in scope

The rule applies to every command whose target is a project-scope table (`history-undo.md` §2.1: a field of `Libraries` or a table of `Project`), decided by the target and not by the namespace. The
commands named by the documents of this round are:

| Command | Library field | Class |
|---|---|---|
| `cmd:material.create`, `cmd:material.update`, `cmd:material.remove` | `materials` | `ProjectEdit` |
| `cmd:material.pattern_create`, `cmd:material.pattern_update`, `cmd:material.pattern_remove` | `patterns` | `ProjectEdit` |
| `cmd:text.font_import`, `cmd:text.font_remove` | `fonts` | `ProjectEdit` |
| `cmd:palette.library_create`, and each `cmd:palette.*` command whose target is a palette of `palettes` | `palettes` | `ProjectEdit` |

`cmd:artdir.set_pattern_tune` and `cmd:artdir.clear_pattern_tune` are document commands, not library commands. They are the
document-scoped carrier of rule 4 that ART names for patterns (`rendering/art-direction/pattern-tunes.md`, `type:PatternTune`): they
write a `PatternTune` that lives in the document, they are accepted from every trust class that holds the rights of the command,
agents included, and the revision rules of §2.1 apply to them. A document-scoped carrier remains the way to give one document a value that differs from the shared entry (rule 4); it is no longer the only way for an agent to change a library. [checks: PC-C4-35, AC-PER-672.1, AC-PER-672.2]

Commands whose target is document content (for example `cmd:material.assign`, which sets the material of one asset node) are
not library commands and follow the document rules of `revisions-branches.md`. [checks: AC-PER-672.3]

### 2.1 Revision behaviour of a document-scoped carrier

PER fixes how any carrier of rule 4 is recorded, whichever owner names it, so that the carrier needs no PER rule of its own:

- A carrier value is part of a `Document` object (an override, a generator instance parameter, an asset field). A command that sets
  it is a document-content command, and it is accepted from every trust class that holds the rights of the command, agents included.
- The command records one revision of kind `Edit` (or `Transaction` inside `txn.apply`) whose `moved` list names the branch bound to
  the envelope's actor for that document (`revisions-branches.md` §3, step 3). An agent's carrier change therefore lands on the
  agent branch, and `main` shows it only after promotion (`mcp/agent-sessions.md`).
- The revision changes the document entity only. `Libraries` and the `ContentHash` of `ProjectState` are unchanged, and no
  `project` branch move is recorded.
- The undo class is the `Undo` field of the carrier's command; the carrier owner states it.
- Where a library entry and a carrier value both name the same property, the carrier value wins in its own document and the library
  entry applies to every other document; no owner rule overrides this (ADR-1643 item 35). [checks: AC-PER-672.6]
- Until an owner names a carrier for a value, an agent cannot make that change (rule 4). DEF-ART-R4-631 tracks ART's carrier for a
  pattern parameter.
[checks: PC-C4-36, AC-PER-672.4, AC-PER-672.5]

## 3. Checkout and undo

- Checkout moves no library entry, for any actor (`revisions-branches.md` §6).
- A library revision changes the `project` branch only, is undoable on the project stack (`history-undo.md` §2.1), and leaves the document undo stacks unchanged.
[checks: AC-PER-673.1, AC-PER-673.2, AC-PER-673.3]

### REQ-PER-118 — Library commands are project edits of any authorized actor

- **Statement:** A library command is accepted from every actor that holds its grant at project scope and refused with `err:permission.denied` from one that does not, in execute and dry-run modes. An accepted library command records its revision on the `project` branch, moves no document branch head, is `undoable`, and one `history.undo` with `document: null` restores the entry it changed.
- **Priority:** must

#### AC-PER-118.1 — Authorized actors write the project branch, undoably

- **Criterion:** For 5,000 generated sessions with a human, a host or an agent actor, counted in two groups: in the group of 2,500 sessions whose actor holds the library command's grant at project scope, every library command envelope is accepted, moves only the `project` branch among the branch heads, records a revision with `undoable = true`, and one `history.undo` with `document: null` restores the `Libraries` and `Project` tables to the values before the command; in the group of 2,500 sessions whose actor holds the grant only at document scope or not at all, every library command envelope returns `err:permission.denied` in execute and dry-run modes and the `ContentHash` of `ProjectState` is unchanged, in 100% of envelopes.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, library_envelope,
        holds(actor_holds_project_grant(E) and library_result(E) == Ok())
        => holds(moved_branch_heads(E) == [project_branch()] and revision_undoable(E) == true
            and project_tables(after(cmd:history.undo(E))) == project_tables(before(E))))
    & all(E, library_envelope,
        holds((\+ actor_holds_project_grant(E)))
        => holds(response_execute(E) == Err("permission.denied")
            and response_dry_run(E) == Err("permission.denied")
            and project_state_hash(after(E)) == project_state_hash(before(E)))).
evidence := [sampled(gen.LibraryEnvelope(ProjectScope()), 2500), sampled(gen.LibraryEnvelope(NoProjectScope()), 2500)].
```

#### AC-PER-118.2 — Carrier changes are document revisions

- **Criterion:** For 2,000 generated sessions in which an agent actor on a document branch sets a document-scoped carrier value, the revision recorded has kind `Edit` or `Transaction`, its `moved` list holds exactly the branch bound to that actor for that document, the `ContentHash` of `ProjectState` and of `Libraries` is unchanged, and the head of `main` is unchanged until promotion, in 100% of sessions.
- **Verification:** property
- **Class:** exact

```formal
statement := all(S, agent_carrier_session,
        holds((revision_kind(S) == Edit() or revision_kind(S) == Transaction())
            and moved(S) == [bound_branch(S)]
            and project_state_hash(after(S)) == project_state_hash(before(S))
            and libraries_hash(after(S)) == libraries_hash(before(S))
            and head(main(S), after(S)) == head(main(S), before(S)))).
evidence := sampled(gen.AgentCarrierSession, 2000).
```

#### AC-PER-118.3 — A command without the grant, or on an identifier no project holds, gets the same refusal, and a dry run returns what execute returns

- **Criterion:** An actor without the grant is refused by the authorization step with `err:permission.denied`, an identifier that no project holds gets the same refusal, and a dry run returns what execute would return. Fails when either refusal differs from `err:permission.denied`, or the dry-run result differs from the execute result.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [actor_without_project_grant(), identifier_no_project_holds()].
do := [library_command_execute(), library_command_dry_run()].
expect := [actor_refusal == Err("permission.denied"), unheld_identifier_refusal == Err("permission.denied"), dry_run_result == execute_result].
```

#### AC-PER-118.4 — An accepted library command records one `Edit` revision that moves the project branch

- **Criterion:** An accepted library command records one revision of kind `Edit`, whose `moved` list names the `project` branch, with `parents` the previous head of that branch, `pre_root` the project root before the command and `root` the project root after it. Fails when more or fewer than one revision is recorded, the kind is not `Edit`, the `moved` list is not the `project` branch alone, or a parent, `pre_root` or `root` is not as stated.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, accepted_library_command,
        holds(revisions_recorded(E) == 1 and revision_kind(E) == Edit()
            and moved_branches(E) == [project_branch()]
            and parents(E) == [previous_project_head(E)]
            and pre_root(E) == project_root_before(E)
            and root(E) == project_root_after(E))).
evidence := universal.
```

#### AC-PER-118.5 — Undo of a library entry after another actor changed it is refused with `err:history.project_conflict`

- **Criterion:** `history.undo` with `document: null` of a library revision is refused with `err:history.project_conflict` when another actor changed the same entry since (H9). Fails when the undo succeeds after another actor changed the same entry, or is refused with another code.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [library_command_recorded_by_actor_a(), same_entry_changed_by_actor_b()].
do := [history.undo(document_null())].
expect := [undo_result == Err("history.project_conflict")].
```

### REQ-PER-672 — Document-scoped carriers are document-content commands and follow the document revision rules

- **Statement:** `cmd:artdir.set_pattern_tune` and `cmd:artdir.clear_pattern_tune` are document commands, not library commands; a document-scoped carrier value is written by a document-content command accepted from every trust class that holds the rights of that command, including agents; and the undo class of a carrier is the `Undo` field of its command.
- **Priority:** must

#### AC-PER-672.1 — The pattern-tune commands are document commands, not library commands

- **Criterion:** `cmd:artdir.set_pattern_tune` and `cmd:artdir.clear_pattern_tune` are document commands and are not library commands. Fails when either command is classified as a library command, or is not classified as a document command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, artdir_pattern_tune_command,
        holds(is_document_command(C) and (\+ is_library_command(C)))).
evidence := universal.
```

#### AC-PER-672.2 — Pattern-tune commands are accepted from every trust class that holds their rights, agents included

- **Criterion:** The pattern-tune commands are accepted from every trust class that holds the rights of the command, agents included. Fails when a trust class holding the rights is refused, including an agent.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_trust_class_holding_pattern_tune_rights(), agent_holding_pattern_tune_rights()].
do := [cmd:artdir.set_pattern_tune(), cmd:artdir.clear_pattern_tune()].
expect := [accepted_for_each_trust_class == true, accepted_for_agent == true].
```

#### AC-PER-672.3 — Commands whose target is document content are not library commands

- **Criterion:** A command whose target is document content, for example `cmd:material.assign`, is not a library command and follows the document rules of `revisions-branches.md`. Fails when such a command is classified as a library command, or does not follow those document rules.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, document_content_command,
        holds((\+ is_library_command(C)) and follows_document_revision_rules(C))).
evidence := universal.
```

#### AC-PER-672.4 — A carrier value set by a document-content command is accepted from every trust class that holds its rights

- **Criterion:** A document-content command that sets a carrier value is accepted from every trust class that holds the rights of the command, agents included. Fails when a trust class holding the rights is refused.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [each_trust_class_holding_carrier_command_rights(), document_with_carrier_value()].
do := [set_carrier_value_by_each_trust_class()].
expect := [accepted_for_each_trust_class == true].
```

#### AC-PER-672.5 — The undo class of a carrier is the `Undo` field of its command

- **Criterion:** The undo class recorded for a carrier command is the `Undo` field of that carrier's command (`history-undo.md` §2.1). Fails when the undo class recorded for a carrier command differs from the `Undo` field of that command.
- **Verification:** property
- **Class:** exact

```formal
statement := all(C, carrier_command,
        holds(undo_class_recorded(C) == undo_field(C))).
evidence := universal.
```

#### AC-PER-672.6 — Which of a library entry and a carrier value wins for the same property

- **Criterion:** Where a library entry and a carrier value both name the same property, the carrier value applies to that document and the library entry applies to every other document.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [fixture("project", project("P")), "library entry E with property colour red", "document A carrying the carrier value colour blue for E", "document B with no carrier for E"].
do := [resolve_property("A", "E", "colour"), resolve_property("B", "E", "colour")].
expect := [result(1) == "blue", result(2) == "red"].
```

### REQ-PER-673 — Checkout and library revisions leave document state unchanged

- **Statement:** Checkout moves no library entry for any actor; a library revision changes the `project` branch only and is undoable on the project stack; and recording a library revision leaves the document undo stacks unchanged.
- **Priority:** must

#### AC-PER-673.1 — Checkout moves no library entry

- **Criterion:** For any actor, checkout of a branch moves no library entry (`revisions-branches.md` §6). Fails when the `Libraries` value after a checkout differs from the value before it.
- **Verification:** property
- **Class:** exact

```formal
statement := all(E, checkout_event,
        holds(library_entries(after(E)) == library_entries(before(E)))).
evidence := universal.
```

#### AC-PER-673.2 — A library revision changes the `project` branch only and is undoable

- **Criterion:** A library revision changes the `project` branch only and is undoable on the project stack (`history-undo.md` §2.1). Fails when a library revision moves any branch other than `project`, or is recorded with `undoable` false.
- **Verification:** property
- **Class:** exact

```formal
statement := all(R, library_revision,
        holds(moved_branches(R) == [project_branch()] and revision_undoable(R) == true)).
evidence := universal.
```

#### AC-PER-673.3 — Recording a library revision leaves the document undo stacks unchanged

- **Criterion:** A library revision leaves the document undo stacks unchanged. Fails when recording a library revision changes any document undo stack.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [document_with_undo_history(), library_command_ready()].
do := [record_library_revision()].
expect := [document_undo_stacks_after == document_undo_stacks_before].
```

### REQ-PER-674 — Library entries are one value for the whole project

- **Statement:** The `Libraries` of a project belong to the project, so every document and every branch reads the same entries and a branch cannot hold its own copy; an agent cannot make a document-specific change to a library value until the owner of that value has named a carrier; and an accepted human library change is visible to agents at their next command.
- **Priority:** must

#### AC-PER-674.1 — Every document and branch reads the same library entries

- **Criterion:** Every document and every branch of a project reads the same library entries. Fails when two documents or branches of one project read different values for one library entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [project_with_several_documents_and_branches()].
do := [read_each_library_entry_from_each_document_and_branch()].
expect := [values_equal_across_documents_and_branches == true].
```

#### AC-PER-674.2 — A branch cannot hold its own copy of a library entry, and checkout never moves one

- **Criterion:** A branch that tries to hold its own copy of a library entry gets none, and checkout never moves a library entry. Fails when a branch holds its own copy of a library entry, or a checkout changes a library entry.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [branch_attempts_own_copy_of_library_entry()].
do := [create_branch_copy_of_library_entry(), checkout_branch()].
expect := [branch_copy_created == false, library_entry_moved_by_checkout == false].
```

#### AC-PER-674.3 — An agent cannot make a document-specific library change until an owner names a carrier

- **Criterion:** An agent that wants a document-specific change to a library value, while no owner has named a carrier for it, cannot make the change. Fails when the agent applies the change without a carrier named by its owner.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [agent_wants_document_specific_change(), no_owner_named_carrier()].
do := [agent_applies_document_specific_change()].
expect := [agent_change_applied == false].
```

#### AC-PER-674.4 — An accepted human library change is visible to agents at their next command

- **Criterion:** An accepted human library change is visible to every agent at its next command, because agents read the project state at the time of each command. Fails when an agent's next command reads the entry's previous value.
- **Verification:** integration
- **Class:** exact

```test
kind := integration.
given := [human_library_change_accepted()].
do := [agent_runs_next_command_reading_entry()].
expect := [agent_sees_changed_entry == true].
```

### TEST-PER-672

- **Verifies:** AC-PER-672.1, AC-PER-672.2, AC-PER-672.3, AC-PER-672.4, AC-PER-672.5, AC-PER-672.6
- **Method:** property for AC-PER-672.1, AC-PER-672.3, AC-PER-672.5; integration for AC-PER-672.2 and AC-PER-672.4; AC-PER-672.6 has no check until the owner answers its question

### TEST-PER-673

- **Verifies:** AC-PER-673.1, AC-PER-673.2, AC-PER-673.3, AC-PER-118.3, AC-PER-118.4, AC-PER-118.5
- **Method:** property for AC-PER-673.1, AC-PER-673.2 and AC-PER-118.4; integration for AC-PER-673.3, AC-PER-118.3 and AC-PER-118.5

### TEST-PER-674

- **Verifies:** AC-PER-674.1, AC-PER-674.2, AC-PER-674.3, AC-PER-674.4
- **Method:** integration (reads across documents and branches, checkout, agent commands after a human change)
