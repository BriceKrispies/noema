# Noema language, Tier 1 front end and spec vocabulary (WG-6694)

Tier 1 is sugar over the Tier 0 clause form of `docs/design/noema-lang-tier0.md`. Every sugar has a stated inverse and a Tier 0 fallback: a file is read to objects (`Noema.Lang.File.elabFile`), and objects are printed back by candidates that are accepted only when they read back to the same object (`Noema.Lang.PrintObj.printFile`). When no candidate verifies, the object is printed as its Tier 0 `object(Id, Term)` clause, so print never loses information and `parse(print)` is the identity on objects. There are no comments (documentation is a `doc` note), no modes and no determinism switch (D2). Tier 2 typed sugar is out of scope: write the explicit forms.

## Clauses

| clause | objects |
|---|---|
| `module eid.impl.` | none: `$x` stands for `eid.impl.x` |
| `type T(A) :: c1(f: Ty, Ty) \| c2().` | `T`, and `T#names` when a field is named |
| `def D :: Ty.` with `D(Pat..) := Body.` | `D` (`defn`), `D#names`, `D#holes` |
| `contract AC-X :: Stmt.` / `property AC-X :: Stmt.` | `eid.claim.ac-x` (`prop`), `#names`, `#holes` |
| `evidence(TEST-X, AC-X, Ev).` / `evidence(AC-X, Ev).` | an `evidence` object on the claim |
| `note T :: kind(..).` | the note `T#kind` |
| `object(Id, Term).` | any object, the Tier 0 clause |

Bodies use the canonical forms `var lit ref app con prim case fn perform fail hole refused`, plus `X is V, Body` (let) and `( C -> T ; E )` chains. Equations with pattern heads are compiled to nested `case`. A binder's name is not part of the definition: names live in the `D#names` sidecar note (one name per slot, and the field count of each case alternative), so renaming a binder changes that note only and the definition keeps its content id (tested).

Holes: `hole(Ty, "reason")` is `fail Ty "hole:reason"` with a `D#holes` marker note; `refused(Ty, "code")` is `fail Ty "refused:code"`.

## Spec vocabulary

Spec ids are atoms that map to the WG-6671 store: `AC-RAS-020.4` is the spec record `eid.spec.ac-ras-020.4` and the claim `prop` `eid.claim.ac-ras-020.4`; `cmd:sprite.create` is the implementation `eid.cmd.sprite.create`. An id absent from the spec store is refused with `lang.dangling_id` and its position. Link notes (`satisfies`, `verifies`, `gate`, `surface`, `assumes`: lists, merged and sorted; `emit`, `doc`, `refused(code, "why")`: one each) have a fixed schema.

Claim roles matter to the kernel. A `contract` is protected: every later transaction must re-verify it, so it must be proven (`decide`) or the commit is rejected. A claim that is bounded-checked, not yet stated, or a hole is a `property`.

## Gates (D7)

`gates` live in notes, and the kernel's `requiredProps` is per transaction, so the front end computes it. For every definition a transaction writes, `note D :: gate([TEST..])` lists tests, each test's `verifies` note lists ACs, and `requiredProps` is the set of those ACs' claims. The kernel then refuses the commit when a required claim is missing or disproven, and the front end refuses before that when a gating test verifies nothing or an AC has no claim (`unresolved`). A hole claim is a stated gap: the commit passes and the audit shows `hole`, while emission stays blocked. `noema-lang gates --db DB` is the Datalog audit of the whole store (`Noema.Lang.Gate.auditProgram`): every gated definition with its ACs and their status (`unresolved`, `hole`, `claimed`, `evidenced`), the gating tests that verify nothing, and the ACs the spec's `Gating` field requires of the command that its authored gate does not reach. The command also checks that the audit and the `requiredProps` builder agree.

## Emission

`Noema.Lang.Gate.reachableHoles snapshot roots` lists every hole or refusal reachable from the roots through definitions. The emitters call it before emitting a root and refuse when it is not empty; `noema-lang holes --root ID` is that check.

## Commands

`noema-lang check | fmt | commit | show | gates | holes` (see `NoemaShell/LangMain.lean`). `commit` builds one `Txn` on the head and goes through `Txn.commit`; the store is never written directly. Run under `plugins/syntax/scripts/sandboxed.sh`.

## Slices

`examples/noema-lang/eidovra-slice/`: `1-palette.nl` (the palette model, REQ-RAS-010/020), `2-sprite-create.nl` (`cmd:sprite.create`, REQ-ASE-498 size rules), `3-status-hole.nl` (a hole and the emission refusal), `negative/` (a gating test that verifies nothing, a disproven gating AC, a dangling id).

## What emitters need

A stable function from root ids to the definitions to emit (`reachableHoles` walks `deps`); the `#names` notes for readable binder names; the `emit` note for targets; and the refusal of holes above. The first runnable slice also needs `decide` over finite domains wider than the kernel now accepts: `all` over `u8` is outside the decidable fragment, so quantified claims are `bounded` (boundary inputs) for now.
