# MCP for the expanded product: parity, discovery, contracts, previews, bulk operations

Owner: MCP. Index: [index.md](index.md). Basis: [tool-generation.md](tool-generation.md) (one tool per command and query), [generic-tools.md](generic-tools.md), [protocol.md](protocol.md), [resources.md](resources.md), [agent-sessions.md](agent-sessions.md), [security.md](security.md), `architecture/derived-content.md`, `architecture/bulk-operations.md`. Decisions: ADR-0010, ADR-0801, ADR-1503. Requirements REQ-MCP-100 to REQ-MCP-104.

The generated tool set already exposes every command and query of every namespace, with decoded payloads, envelopes, sessions, permissions, transactions, dry runs, progress and cancellation. This file adds what the expansion needs on top and fixes the invariant that the graphical interface has no privileged operation. It adds no tool that edits the model outside the registry: an agent changes state only by calling the generated tool of a command.

## 1. The interface has no privileged operation

### REQ-MCP-100 — Every state change of the graphical interface is a command an agent can send
- **Statement:** Every interactive element of the frontend that changes document, project, session or preference state sends exactly the commands named in its definition, through the one dispatcher; the shell contains no state write outside `transition`; and every command the interface sends is an MCP tool (REQ-MCP-016) subject to the same capability check as for an agent, except the host-only commands of tool-generation.md §8, which no interface element sends either.
- **Priority:** must

#### AC-MCP-100.1 — Elements equal tools
- **Criterion:** The static audit of all `ui:` definitions that carry a `Command` field finds that every named `cmd:` has a generated tool, that the set of commands the dispatcher can emit (extracted from the dispatcher's match arms) equals the set named by the `ui:` definitions plus the commands of the keymap, and that no interactive element names none.
- **Verification:** static-analysis (TEST-MCP-100)
- **Class:** exact

```formal
statement := all(E, ui_element, holds(ui.element_is_interactive(E)) => holds(array.all(ui.element_commands(E), C => mcp.has_tool(C)))) & holds(ui.dispatcher_commands() == ui.documented_commands()).
evidence := [static("audit of ui element definitions"), static("audit of the dispatcher arms")].
```

#### AC-MCP-100.2 — Same result through both surfaces
- **Criterion:** For 300 command payloads drawn over the golden documents, the state after sending the command from a human actor through the dispatcher equals the state after the same envelope from an agent actor with the capability, compared by the normalised content hash.
- **Verification:** integration (TEST-MCP-101)
- **Class:** exact

```test
kind := integration.
given := [golden_documents, command_payloads(300)].
do := [apply_as_user_through_dispatcher, apply_as_agent_through_mcp, compare_normalised_hashes].
expect := [hashes_equal_for_all == true].
```

## 2. Capability discovery

`tools/list` (protocol.md §4) already lists every tool with its schema. It is flat and large. Discovery adds a grouped, filterable and self-describing view of the same registry.

### type:AgentCapabilityEntry

- **Owner:** MCP

```rust
pub struct AgentCapabilityEntry {
    pub tool: ToolName,                 // generated or generic tool name
    pub target: ToolTarget,             // the cmd: or qry: id it exposes
    pub domain: CapabilityDomain,       // from the table of §2.1
    pub summary: String,                // first sentence of the registry title
    pub mutates: bool,                  // true for a command
    pub cost: CostClass,                // Inline, Job or Batch (§3)
    pub undoable: bool,                 // one undo step per call (`Undo` field of the command)
    pub required: Vec<Capability>,      // SEC capabilities the session must hold
    pub granted: bool,                  // whether the calling session holds them now
    pub bulk_forms: Vec<ToolName>,      // generic tools that compose it in bulk (txn_execute, batch, ...)
    pub schema_hash: ContentHash,       // hash of the input schema, so a client can cache
}

pub enum CapabilityDomain {
    Documents, PixelDrawing, Selection, Layers, Palettes, Animation, Rigging, Procedural,
    Scene3d, Lighting, Materials, Scenes, Assets, Previews, Validation, Export, History, Diagnostics, Session,
}

pub enum CostClass { Inline, Job, Batch }
```

### 2.1 Domains and the brief's capability list

The domain of a tool is a function of its namespace, in this table (brief section 9, one row per bullet). A namespace added by a later slice names its domain in its own file; the registry lint fails a namespace with no domain.

| Brief bullet | Domain | Namespaces (existing) | Added by other slices |
|---|---|---|---|
| Discover capabilities and contracts | Session | `agent` (this file) | |
| Inspect application state | Session, Diagnostics | `app`, `diag`, `job`, `workspace`, `panel`, `viewport`, `ui` | |
| Inspect project structure | Documents, Assets | `project`, `document`, `asset`, `branch`, `revision`, `dep` | asset management |
| Query asset definitions and dependencies | Assets | `asset`, `dep`, `clip`, `material` | asset management |
| Query document contents | Documents | `sprite`, `layer`, `cel`, `frame`, `tag`, `slice`, `qry:*` reads | |
| Create and modify documents | Documents | `document`, `sprite`, `project` | |
| Pixel-level drawing | PixelDrawing | `draw`, `brush`, `cel`, `color`, `tool`, `image` | |
| Selections and transformations | Selection | `selection`, `mask`, `transform`, `clipboard` | |
| Layers, masks, effects | Layers | `layer`, `mask`, `override`, `conflict`, `bake` | non-destructive |
| Palettes | Palettes | `palette`, `artdir` | pixel utilities |
| Animation timelines | Animation | `anim`, `clip`, `key`, `curve`, `animstate`, `frame`, `tag` | animation |
| Skeletal rigs | Rigging | `rig`, `bone`, `ik`, `skin`, `socket`, `pose` | animation |
| Procedural graphs | Procedural | `generator`, `variation` | procedural |
| 3D assets | Scene3d | `geometry`, `camera` | 3D |
| Lighting and material maps | Lighting, Materials | `material`, `artdir`, `render` | lighting |
| Complete scenes | Scenes | `scene`, `terrain`, `biome`, `scatter` | scenes |
| Project assets | Assets | `asset`, `project` | asset management |
| Render previews | Previews | `render`, `camera`; generic `render_preview` | |
| Capture viewport output | Previews | `viewport` (`qry:viewport.capture`) | |
| Intermediate rendering results | Previews | `dep` (`qry:dep.product`), `render` (`qry:render.inspect_pixel`) | procedural, 3D |
| Validate against constraints | Validation | `validate`, `artdir` (`cmd:artdir.set_constraints`), `sprite` (`qry:sprite.validate`) | pixel utilities |
| Batch operations | Session | generic `txn_execute`, `batch`, `qry:txn.plan` | |
| Exports | Export | `export`, `sheet` | scenes |
| Operation errors and diagnostics | Diagnostics | `diag`, `job`, every `err:` of the outcome | |
| Undo and redo | History | `history` | |
| Atomic transactions | Session | `txn`, generic `txn_execute` | |

**Namespaces added by the expansion slices and the older namespaces the table above omits (review WG-6849).** No slice file names a domain for these namespaces, and the registry lint fails a namespace with no domain, so the table below is the single assignment. A namespace not in either table is a lint failure.

| Namespaces | Domain |
|---|---|
| `autosave`, `component`, `node`, `grid`, `guide` | Documents |
| `catalog`, `external` | Assets |
| `channel` | Materials |
| `lighting` | Lighting |
| `model` | Scene3d |
| `sim`, `physics` | Procedural |
| `dither`, `font`, `text`, `refboard` | PixelDrawing |
| `fx`, `smart`, `vector`, `tilemap`, `tileset` | Layers |
| `tilelayer`, `tilerule` | Scenes |
| `hw` | Validation |
| `onion` | Animation |
| `effect`, `embed`, `extension`, `input`, `permission`, `prefs`, `script` | Session |

### qry:agent.capabilities — List capabilities by domain

- **Satisfies:** REQ-MCP-101
- **Gating:** REQ-MCP-101
- **Limits:** limit.mcp_capabilities_page_max
- **Parameters:** `{ domain: Option<CapabilityDomain>, text: Option<String>, only_granted: bool, limit: u32, cursor: Option<String> }`
- **Result:** a page of `AgentCapabilityEntry` in ascending `tool` order and the next cursor (the last tool returned, protocol.md §4); `only_granted` keeps entries whose `granted` is true; `text` matches the tool name and summary by the token rule of `qry:ui.palette_search`.
- **Errors:** `err:agent.invalid_arguments` (details: `field`) for a `limit` outside `1..=500`.
- **Surfaces:** MCP tool `agent_capabilities`; UI: `ui:panel.mcp_operations` capability list; CLI `eidovra agent capabilities`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `Limit < 1 or Limit > limit.mcp_capabilities_page_max` | `err:agent.invalid_arguments` | `AC-MCP-101.1` |
| 2 | `true` | `ok(mcp.capability_page(State, Actor, Domain, Text, OnlyGranted, Limit, Cursor))` | `AC-MCP-101.1` |

**Limits table.**

| Name | Value | Unit | Ref |
|---|---|---|---|
| `limit.mcp_capabilities_page_max` | `500` | entries | `REQ-MCP-101` |

## 3. Contracts: preconditions, postconditions, cost, undo

A tool's contract is generated from the registry's own fields, so it cannot disagree with the command. The `Gating`, `Errors`, `Undo`, `Effects` and `Limits` fields and the decision table of a command are the source.

### type:AgentToolContract

- **Owner:** MCP

```rust
pub struct AgentToolContract {
    pub tool: ToolName,
    pub target: ToolTarget,
    pub preconditions: Vec<ContractClause>,   // one per refusal row of the decision table, in row order
    pub postconditions: Vec<ContractClause>,  // one per success row: what the result and the state satisfy
    pub errors: Vec<ContractError>,           // code, details keys, the row that raises it
    pub undo: UndoDescription,                // steps, what is restored, whether history records a revision
    pub effects: Vec<EffectKind>,             // eff: heads of the Effects field
    pub cost: CostClass,
    pub idempotent: bool,                     // applying twice equals applying once (declared by the owner; default false)
    pub limits: Vec<LimitRef>,
    pub impact_supported: bool,               // dry_run returns an ImpactReport (derived-content.md §8)
}

pub struct ContractClause { pub row: u32, pub when: String, pub text: String }   // `when` is the decision-table guard text, `text` its plain statement
```

### qry:agent.contract — Read the contract of one tool

- **Satisfies:** REQ-MCP-102
- **Gating:** REQ-MCP-102
- **Limits:** none
- **Parameters:** `{ tool: ToolName }`
- **Result:** `AgentToolContract`.
- **Errors:** `err:agent.unknown_tool` (details: `tool`).
- **Surfaces:** MCP tool `agent_contract`; UI: the help popup of a command's menu row and the MCP operations panel; CLI `eidovra agent contract <tool>`.

**Decision table.**

| # | When | Outcome | Ref |
|---|---|---|---|
| 1 | `\+ mcp.has_tool_named(State, Tool)` | `err:agent.unknown_tool` | `AC-MCP-102.1` |
| 2 | `true` | `ok(mcp.tool_contract(State, Tool))` | `AC-MCP-102.1` |

**Cost class rule.** A command is `Job` when its `Effects` field lists `eff:Job` or its decision table can return an effect list holding `eff:Job`; `Batch` when it is one of the generic tools `txn_execute`, `batch`, or when its payload holds a collection with a limit above 64 elements; `Inline` otherwise. The class decides the progress and cancel rule of the interface (REQ-UI-2204) and the default `timeout_ms` guidance of the client.

### Errors

| Code | When | Details |
|---|---|---|
| `err:agent.unknown_tool` | `qry:agent.contract` names a tool that is not in the registry | `tool` |

## 4. Permissions and validation for the expanded surface

1. Every new command and query is gated by the capability of its namespace (`read.<ns>`, `write.<ns>`; security/capabilities.md). The namespace `dep` is `read.dep` for its queries; the commands that change corrections are `write.override`, `write.conflict` and `write.bake`.
2. A command that removes correction content or project-wide data (derived-content.md §6.6) is destructive: it requires `mcp.allow_destructive` and the `expected_impact_hash` of a dry run (REQ-ARCH-209). A session without the capability gets `err:permission.denied` with no detail, as everywhere (rulings-r1 R2.3).
3. A bulk operation checks every command of the plan against the grant before the first one is applied (rule G-3 of generic-tools.md), so a plan never half-applies for lack of a capability.
4. Validation against explicit constraints is `qry:validate.*` and `qry:sprite.validate`; a constraint profile (palette, size, retro hardware) is data of the art direction or the sprite, so an agent sets constraints with the same commands as a person and validates with the same queries (the pixel-utilities slice owns the profile types).

## 5. Previews, captures and intermediate results

| Need | Tool | Contract |
|---|---|---|
| Render a view of an asset, sprite or scene | generic `render_preview` | command-backed (ADR-0812); returns a resource URI of the output |
| See what a viewport shows | `viewport_capture` (`qry:viewport.capture`) | the displayed product in a region plus structured overlays; no chrome |
| Inspect a pixel | `render_inspect_pixel` (`qry:render.inspect_pixel`) | per-pixel provenance |
| Inspect any stage product or the output of one graph node | `dep_product` (`qry:dep.product`) | derived-content.md §8; `wait` controls blocking |
| Explain why a product is stale or what a correction does | `dep_explain` | derived-content.md §8 |
| See the operations an agent has done | `ui:panel.mcp_operations`, `qry:agent.audit` | agent-sessions.md |
| Compare two revisions | `compare_revisions` | generic-tools.md §9 |

Images are returned by resource URI, never inline above the inline bound of resources.md §5; a client reads them with `resources/read`.

## 6. Bulk operations

The tools for bulk work are those of generic-tools.md (`txn_execute`, `batch`, `dry_run`) plus the planning query `qry:txn.plan` of `architecture/bulk-operations.md` with `ResultRef` and `ForEach`. `txn_execute` accepts a template, plans it in one runtime turn and applies the flat result; `expected_plan_hash` ties an executed call to a previously inspected plan. A job-backed bulk operation (a bake of many clips, an export of many assets) is one command whose payload names the set, with progress and cancellation (protocol.md §7, §8), and is not a long transaction.

## 7. Requirements

### REQ-MCP-101 — Capabilities can be discovered by domain and filtered by grant
- **Statement:** `qry:agent.capabilities` lists every tool exactly once, in ascending tool name order, with its domain, cost, grant state and schema hash; the union of its pages equals the set of tools of `tools/list` for the session; each namespace has a domain.
- **Priority:** must

#### AC-MCP-101.1 — Complete and consistent
- **Criterion:** Paging through `qry:agent.capabilities` with limit 50 returns a set of tools equal to the set of `tools/list` of the same session; each entry's `schema_hash` equals the hash of the schema `tools/list` returns for it; `only_granted` returns exactly the tools whose call would not be `err:permission.denied` for the session; the registry lint finds zero namespaces without a domain.
- **Verification:** mcp-contract (TEST-MCP-102)
- **Class:** exact

```test
kind := mcp_contract.
given := [session_with_author_profile, limit(50)].
do := [page_through_capabilities, read_tools_list, call_one_tool_per_ungranted_entry, lint_namespace_domains].
expect := [tool_sets_equal == true, schema_hashes_equal == true, only_granted_matches_permission == true, namespaces_without_domain == 0].
```

### REQ-MCP-102 — A tool's contract is generated from its registry definition
- **Statement:** `qry:agent.contract` returns one precondition clause per refusal row and one postcondition clause per success row of the command's decision table, its errors with details keys, its undo, effects, cost class and limits; and a dry run of a command that supports impact returns the `ImpactReport` of `architecture/derived-content.md` §8.
- **Priority:** must

#### AC-MCP-102.1 — Contract equals definition
- **Criterion:** For each of the 40 sampled commands of 10 namespaces, the clause count equals the number of refusal and success rows, the error codes equal the `Errors` field, and the cost class equals the rule of §3; the contract of a tool missing in the registry is `err:agent.unknown_tool`.
- **Verification:** mcp-contract (TEST-MCP-103)
- **Class:** exact

```test
kind := mcp_contract.
given := [sampled_commands(40), namespaces(10)].
do := [read_contract_for_each, compare_with_registry_rows, read_contract_of_unknown_tool].
expect := [clause_counts_equal_rows == true, errors_equal_errors_field == true, cost_class_equals_rule == true, unknown_tool_error == "agent.unknown_tool"].
```

### REQ-MCP-103 — Every capability named by the brief is reachable by tools
- **Statement:** Each bullet of brief section 9 has at least one tool in the domain given by the table of §2.1, and the traceability matrix lists it; a bullet without a tool is a registry-lint failure.
- **Priority:** must

#### AC-MCP-103.1 — Domain coverage
- **Criterion:** The registry lint maps each of the 25 bullet rows of §2.1 to at least one existing tool and reports zero unmapped rows once the slices named in the last column of the table are merged.
- **Verification:** static-analysis (TEST-MCP-104)
- **Class:** exact

```formal
statement := all(B, brief_capability_bullet, holds(array.len(mcp.tools_for_bullet(B)) >= 1)).
evidence := exhaustive.
```

### REQ-MCP-104 — Every destructive or project-wide command is permitted, previewed and echoed
- **Statement:** A destructive command is refused without `mcp.allow_destructive`; its `dry_run` returns the `ImpactReport`; execution with an `expected_impact_hash` that differs from the current report is `err:dep.impact_changed`; a bulk plan is checked for capabilities as a whole before it runs.
- **Priority:** must

#### AC-MCP-104.1 — Destructive path
- **Criterion:** For each of 6 destructive commands, a session without `mcp.allow_destructive` gets `err:permission.denied` and no state change; with it, a stale `expected_impact_hash` gets `err:dep.impact_changed`; a plan whose last command lacks a capability applies none of its commands.
- **Verification:** mcp-contract (TEST-MCP-105)
- **Class:** exact

```test
kind := mcp_contract.
given := [destructive_commands(6), session_without_allow_destructive, plan_with_ungranted_last_command].
do := [call_each_destructive, enable_allow_destructive_and_call_with_stale_hash, submit_plan].
expect := [denied_without_flag == true, impact_changed_with_stale_hash == true, plan_applied_commands == 0].
```

## 8. Tests

### TEST-MCP-100 — Interface elements equal tools
- **Verifies:** AC-MCP-100.1
- **Method:** static-analysis

### TEST-MCP-101 — Same state through both surfaces
- **Verifies:** AC-MCP-100.2
- **Method:** integration

### TEST-MCP-102 — Capability discovery
- **Verifies:** AC-MCP-101.1
- **Method:** mcp-contract

### TEST-MCP-103 — Contract generation
- **Verifies:** AC-MCP-102.1
- **Method:** mcp-contract

### TEST-MCP-104 — Domain coverage of the brief
- **Verifies:** AC-MCP-103.1
- **Method:** static-analysis

### TEST-MCP-105 — Destructive and bulk permission
- **Verifies:** AC-MCP-104.1
- **Method:** mcp-contract
