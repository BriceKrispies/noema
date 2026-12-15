# Core terms

These terms are fixed by `contracts.md` and used by every subsystem.

- **Functional core** (`term:functional-core`): The set of pure crates that contain all domain logic; they have no effects and no hidden state (contracts.md §2).
- **Boundary adapter** (`term:boundary-adapter`): An effectful component that executes effects or turns external input into commands, and contains no domain logic.
- **Command** (`term:command`): A serializable request to change application state, applied by `transition`; identified as `cmd:<namespace>.<verb>`.
- **Query** (`term:query`): A serializable request to read application state, answered by the pure function `query`; identified as `qry:<namespace>.<noun>`.
- **Effect** (`term:effect`): A data description of an external action, returned by `transition` and executed only by a boundary adapter.
- **Transition** (`term:transition`): The pure function `transition(state, envelope) -> Result<(state, effects), error>`, the only way application state changes.
- **Job** (`term:job`): An expensive pure computation, run off the UI thread as resumable steps and requested with `Effect::Job`.
- **Authored id** (`term:authored-id`): An id allocated from a replica id and a per-replica counter for content created by an actor.
- **Derived id** (`term:derived-id`): An id computed by hashing a derivation key, given to generator-produced entities so they keep identity across regeneration.
- **Replica** (`term:replica`): An id-allocation namespace belonging to one writer (an installation, an agent session, a CLI run).
- **Canonical renderer** (`term:canonical-renderer`): The deterministic CPU renderer whose output is authoritative for exports, golden images and pixel inspection.
- **Derived store** (`term:derived-store`): The content-addressed, non-authoritative cache of derived data inside `AppState`.
- **Art direction** (`term:art-direction`): The project-level data that defines the shared visual language of generated and authored assets.
- **Seed** (`term:seed`): A 64-bit value from which all randomness of a computation is derived, by stream derivation and counter-based drawing.
