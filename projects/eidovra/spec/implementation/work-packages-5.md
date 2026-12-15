# Work packages WP-63 and WP-64 (hosted platform, WG-6871)

Owner: IMPL. Added by WG-6871: live editing (`collaboration/`) and the hosted service (`service/`). Format and gates as in [work-packages.md](work-packages.md). Dependencies are by emitted type or runtime interface, not by time.

### WP-63 — Live editing: rooms, ordered relay, presence and per-actor undo

- **Scope:** the room runtime and protocol, the client's confirmed and predicted state, convergence and desync recovery, offline queue, presence, and the `live` namespace of `collaboration/`; the live gate of `architecture/transition.md` §3.2; the `Undo` revision kind.
- **Requirements:** REQ-COL-001, REQ-COL-002, REQ-COL-003, REQ-COL-004, REQ-COL-005, REQ-COL-006, REQ-COL-007, REQ-COL-008, REQ-COL-009, REQ-COL-010, REQ-COL-011, REQ-COL-012, REQ-COL-013, REQ-COL-014, REQ-COL-015, REQ-COL-016, REQ-COL-017, REQ-COL-018
- **Depends on:** WP-02, WP-03, WP-36, WP-37, WP-38, WP-39, WP-41, WP-60, WP-50.
- **Completion gate:** TEST-COL-001, TEST-COL-002, TEST-COL-003, TEST-COL-004. Scenario gate: none.

### WP-64 — Hosted service: accounts, storage, sync, sharing, hosted agents and abuse controls

- **Scope:** the service runtime and the records, tables and limits of `service/`; the `Sync` effect and `StoreLocation::Remote` in the hosts; the hosted page policy.
- **Requirements:** REQ-SVC-001, REQ-SVC-002, REQ-SVC-003, REQ-SVC-004, REQ-SVC-005, REQ-SVC-006, REQ-SVC-007, REQ-SVC-008, REQ-SVC-009, REQ-SVC-010, REQ-SVC-011, REQ-SVC-012, REQ-SVC-013, REQ-SVC-014, REQ-SVC-015, REQ-SVC-016, REQ-SVC-017, REQ-SVC-018, REQ-SVC-019, REQ-SVC-020, REQ-SVC-021
- **Depends on:** WP-36, WP-37, WP-39, WP-41, WP-42, WP-60, WP-63, WP-50.
- **Completion gate:** TEST-SVC-001, TEST-SVC-002, TEST-SVC-003. Scenario gate: none.
