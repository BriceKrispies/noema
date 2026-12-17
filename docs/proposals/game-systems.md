# Building playable worlds in Noema

**Design proposal · WG-7168 · [Noema's games language goal](../agents/BRIEF.md) (WG-6295)**

A designer moves the cathedral across the underground lake. The bridge should follow
its entrance. The procession needs a new route. A conversation on the steps still
needs two reachable standing places and a clear shot. A player who already repaired
the bell must keep that achievement after the update.

**The design target is to make that one change to the cathedral, then ask Noema
what follows, what broke and what still needs an author.** The answer should include
the rules, objects and play histories that support it.

The proposal uses **one game engine for games written in Nyn or Noema**. Both
languages target the same engine services for simulation, animation, streaming
and rendering.

This proposal covers games with interlocking systems and long narrative histories.
The engine should also support a racing game with no dialogue, a city simulation
with no player avatar, or an action game with no quest log. Each game chooses the
libraries it needs. The Cathedral District exercises them together.

[Authoring](#what-an-author-edits) · [Simulation](#how-a-world-advances) ·
[Story](#a-story-that-survives-the-player) · [Queries](#questions-and-sweeping-edits) ·
[Generation](#generating-a-place-that-characters-can-use) · [Animation](#one-performance-system-for-play-and-cinema) ·
[Interchange](#working-with-blender-and-other-tools) · [Game engine](#one-game-engine-for-nyn-and-noema) ·
[Validation](#what-would-demonstrate-the-design)

## What an author edits

In a Noema project, author gameplay, content, generators, performances and direction
directly in **Noema**.
An author can write a clause, manipulate a curve, drag a doorway in a viewport or
ask an agent to propose a change. Each editor submits a typed transaction against a
specific revision. Reading the resulting objects back must explain the edit without
requiring the editor that made it.

Keep the three representation layers from [VISION](../VISION.md). Higher-level game
concepts are families of ordinary definitions, values, relations and contracts at
Layer 3. An artist's timeline and a writer's dialogue graph are views of those
objects. No additional kernel layer or privileged game object is required.

| Concern | Representation and owner |
|---|---|
| Game semantics | Layer 3 types, pure definitions, explicit state transitions, properties and effect requests. Domain libraries define what a joint, recipe or faction means. |
| Native authoring | [Noema clauses](../noema-lang.md) and editors over the same logical identities. New syntax must elaborate to existing objects and print back with the same content IDs. |
| Ingested programs | Layer 2 retains the language's resolved meaning, such as Nyn NMIR. Layer 1 retains source facts. A supported edit travels back through that dialect's inverse and writer. |
| Foreign assets | A format plugin records supported structure, identities, provenance and source facts. A mapping connects joints, materials and other elements to domain roles. |
| Delivery | A target compiles a reachable set of definitions and packages derived products. Each target declares its authority, dependencies and agreement checks. |

The [architecture specification](../SPEC.md), [composition decisions](composition-synthesis.md)
and [language design](noema-lang-synthesis.md) govern the underlying mechanisms.
The domain libraries, import mappings, runtime policies and acceptance scenarios
below are proposals. The two `noema` examples use the current language. The
plain-text signatures describe proposed interfaces.

### Where the Valley experiments draw the line

| Experiment | What it demonstrated | What remains to demonstrate |
|---|---|---|
| Autumn (WG-7146, WG-7149, WG-7151) | Selected scalar edits could be traced back to Nyn, compiled and rendered by the engine's native renderer. | General discovery and refresh of dependent shader objects. The experiment used an explicit list of material consumers (WG-7150). |
| Cavern (WG-7154) | Noema evaluated a typed layout. A custom exporter adapter built Nyn code that emitted the layout and sampled its paths. The revised exporter could be ingested at Layer 3. | The mesh generation and rendering were separate Python and OpenGL code. A native cavern requires reusable Noema generators, native world baking and captures from the running engine. |

Recovering a function from compiled code establishes a computational representation.
Recognising that it generates a *walkable bridge* requires evidence for the bridge's
interface and laws. Keep an uncertain match as a candidate. Require a confirmed
binding or an explicit author decision before using it to rewrite a world.

### Identity and provenance

Keep four identities distinct throughout the tools and runtime.

| Identity | Example | Meaning |
|---|---|---|
| Logical definition | Cathedral west door | Survives a rename, repositioning or change in construction. |
| Content ID and revision | The door definition at a particular snapshot | Pins the exact implementation and the context in which it ran. |
| World instance | The west door in one campaign | Owns persistent state such as damage, locks and ownership. |
| Generated element | Left hinge of that door | Derived from parent identity and a stable role or persistent element key. Mesh indices and array positions are transient. |

A generated element records the generator revision, input keys, seed, parameters and
local role. A baked result additionally records its target, tool hashes, build options
and output digest. Keep reverse mappings through batching and level-of-detail changes.
Selecting a rendered arch should reveal its span, generating rule and editable inputs.
If one draw represents several contributors, return all candidates.

## How a world advances

Separate **what game was authored** from **what happened while playing it**.
A project revision pins rules, authored content, generators, asset bindings and schemas.
A campaign pins a revision and carries mutable world state, a simulation clock,
scheduled work and history. Forking a save creates a different future under the same
rules. Editing a rule creates a new project revision. Moving a campaign between the
two requires an explicit compatibility decision.

```text
decide    (rules, world, command)           -> Rejection | ProposedChanges
commit    (world, validatedChanges)         -> World × Events
react     (rules, world, events)            -> ScheduledCommands
present   (world, observations, viewState)  -> ViewState × PresentationRequests
```

These signatures describe game code. A game action does not open a Noema repository
transaction for each frame. The compiled simulation applies the same pure rules to
compact runtime data. The shell alone performs approved I/O.

**A turn or tick has a defined order.** Admit commands by simulation time, phase,
initiative, stable actor ID and input sequence. Evaluate independent reads in bulk.
Validate writes against the state in that order, re-evaluating stale proposals. Commit
each action atomically. Emit events with a stable ID, actor, cause, affected identities
and state changes. Reactions enter a later phase through a bounded queue. A content
cycle that exhausts the bound produces a replayable diagnostic and aborts the affected
step. It must never silently drop a consequence.

For example, two players request the same last ingot. The first valid transfer owns
it. The other receives a refusal naming the unavailable input. A failed craft cannot
consume the leather, advance a quest or play a success animation. Replaying the same
command ID cannot mint a second item.

In cooperative play the authority orders both players' commands. A client may
predict movement and show a pending trade. Confirm the trade, reward and any
shared dialogue choice only on the authoritative result. On disagreement, restore
the last confirmed state and replay unacknowledged input. Deduplicate audio and
visual cues by event identity. Replicate only facts visible to that player.

### Shared rules across systems

| System | Authoritative facts | Behaviour derived from them |
|---|---|---|
| Inventory and equipment | Item identity, stack quantity, containment, owner, custodian, slot, mass | Carry load, theft, encumbrance, free hands. Prevent containment cycles and duplicate custody. |
| Crafting and trade | Recipes, substitutions, tools, stations, skills, provenance, prices | Feasible production, costs and by-products. Check quantities and transfer all outputs together. |
| Combat and environment | Actions, initiative, damage types, surfaces, contact, status durations | Wet armour conducts a shock. A reaction can interrupt a channelled repair. Resolve immunity and stacking in declared order. |
| Society and behaviour | Social ties, offices, factions, schedules, needs, rights and possessions | Inheritance, succession, testimony, trade routes and alternative service providers. |
| Time and space | Clock, regions, portals, occupancy and routes | Travel time, visibility, missed appointments, accessibility and persistent off-screen consequences. |

No central switch lists every interaction. A rule names the facts it reads, the
changes it proposes and the events it can produce. Adding a new conductive material
should exercise the existing contact rule. The author chooses whether it conducts
through a carried container. An explicit example fixes the choice.

## A story that survives the player

The cathedral bell is broken. Aldren is the smith who can repair it. His daughter
Elara can inherit his notebook. The party can also learn the technique, steal the
metal, repair the bell before meeting either character, or deliberately silence it.

Model the storyline as authored beats with entry conditions, roles, choices, deadlines
and consequences. A quest observes a desired outcome and the events that led to it.
Its journal is a projection of that evidence. Authors can require a particular method,
forbid an outcome or write a unique response. Generic rules do not decide the dramatic
meaning of an event.

### A rule that runs in Noema today

This example answers whether a repair can proceed given an available smith or a
learned technique and three ingots. A caller establishes smith availability from
life, access and willingness. The learned technique belongs to the acting party.
The result is a preview. The action still has to validate and commit the transfer.

```noema
module bell.

type $Repair :: Restored(paid: bool) | Broken(smithAvailable: bool, bookLearned: bool, ingots: int).
type $Outcome :: AlreadyRestored() | NeedSkill() | NeedMetal() | Ready(remaining: int).

def $assess :: arrow(adt($Repair, []), [], adt($Outcome, [])).
$assess(Restored(_)) := con($Outcome, [], 'AlreadyRestored', []).
$assess(Broken(Smith, Book, N)) :=
  ( prim(boolOr, [Smith, Book]) ->
      ( prim(intLe, [lit(int(3)), N]) ->
          con($Outcome, [], 'Ready', [prim(intSub, [N, lit(int(3))])])
        ; con($Outcome, [], 'NeedMetal', []) )
    ; con($Outcome, [], 'NeedSkill', []) ).
```

Save the fenced text as `bell.nl`. In a directory with a fresh example database, run
`noema-lang commit --in bell.nl --db bell.db --author design` using the built Noema
tools. The following are reference-machine examples of `bell.assess`. The table
uses constructor notation for readability.

| Input | Result | Design reason |
|---|---|---|
| `Broken(true, false, 3)` | `Ready(0)` | The available smith supplies the skill. |
| `Broken(false, true, 4)` | `Ready(1)` | The party can continue after his death. |
| `Broken(false, true, 2)` | `NeedMetal` | Knowledge does not create inventory. |
| `Broken(false, false, 4)` | `NeedSkill` | Owning a book and learning its contents are separate events. |
| `Restored(false)` or `Restored(true)` | `AlreadyRestored` | The repair is complete regardless of reward state. |

In a full quest, use a separate reward claim keyed by campaign, quest, outcome and
beneficiary. This keeps an unpaid reward claimable when the original smith dies
and prevents two simultaneous claims from succeeding.

### Continuity and point of view

Suppose the player kills Aldren without witnesses. The simulation records the true
cause. A courier later reports only the death. Elara then receives forged evidence.

| Perspective | What is justified | Allowed scene |
|---|---|---|
| World history | The player killed Aldren at the forge. | A replay can reconstruct the event. |
| Elara after the courier | She knows Aldren died. She lacks a source for the killer's identity. | She mourns and asks for help. |
| Elara after the forgery | She believes the Inquisitor did it. | She may accuse the Inquisitor. The accusation can be false. |
| Party journal | The player discovered the notebook but has not read it. | Show possession. Keep the recipe unavailable. |

Represent observation, testimony, inference, deception and retraction with sources
and times. A belief can conflict with truth. Preserve the earlier belief when later
evidence changes it. Separate the player's discovered information from the viewpoint
of a particular companion. Apply visibility rules before constructing dialogue
choices, journal entries and client-facing explanations.

A dialogue node binds a speaker, audience, intent, authored lines, guards, choices
and effects. Give each line a stable localization key and explicit references to
the claims it relies on. A spoken lie is an intentional act. A sincere claim requires
the specified knowledge or belief. Free prose without annotations remains subject
to editorial review. A checker cannot establish its meaning from the text alone.

Commit a choice once at its authored decision point. An interrupted conversation
records the last committed beat. On resume, recheck roles, reachability and knowledge.
A dead speaker may be replaced only by an authored alternative, such as reading a
letter. Skipping the camera sequence must preserve the same committed decisions.

## Questions and sweeping edits

A designer asks, *If the cathedral fell fifty years ago, which stories still depend
on it standing?* Start from the building's identity. Follow references to entrances,
offices, ceremonies, suppliers, faction rights, memories, performances and save data.
Carry the world date and point of view along each edge. A witness can remember a
building that no longer stands. A procession cannot enter it today.

Build on [entity queries](../design/entity-queries.md) and the
[Datalog design](../design/query-datalog.md) for program structure. Add indexed
relations for domain facts and campaign traces. A query must identify the project
revision, campaign branch, instant or interval, viewer and scope it read. Keep
the following answers distinguishable in the editor.

| Question | Method and evidence |
|---|---|
| Which lines assume an intact nave? | Join annotated claims to scene guards. Show the lines, guard expressions and unannotated material outside the search. |
| Why did Elara miss the procession? | Follow an actual event chain from a flooded path to a route failure and the missed appointment. Include the tick and rule at each edge. |
| Can a player restore the bell after losing both smith and notebook? | Search from a named save over a declared set of commands and horizon. Return a playable witness, or state the explored bound and omitted actions. |
| Can a reward ever be claimed twice? | Seek a proof that every allowed transition preserves uniqueness, including migration and retries. State the assumptions and which executable implementations the proof covers. |

An incomplete index, opaque callback or exhausted search returns **unknown** for
claims beyond its coverage. An event trace explains one run. To test a proposed
cause, fork before the event, change that input and replay with the other inputs
pinned. Report where the histories first diverged.

### An edit is a reviewable transaction

1. **Select** the building, effective date and campaigns in scope. Freeze the query
   result and its revision. Protect historical references, acquired items and earned
   rewards. A changed read dependency invalidates the preview.
2. **Propose** a dated collapse, ruined geometry, transferred offices and a procession
   ending at the memorial. Present alternative story decisions to the writer. A
   dependency on the bishop does not say who should succeed him.
3. **Preview** old and new facts, affected outputs, example saves and traces side by
   side. Report changed, preserved, unsupported and ambiguous results separately.
   Include the exact choices that now dead-end and the first failed precondition.
4. **Check** types, references, domain laws, compilability, target behaviour and
   compatibility with protected histories. Commit against the pinned base or return
   conflicts. Publish a complete package atomically. Keep the previous revision and
   save available for rollback.

A second, independent review can challenge the result with hostile play histories
and visual comparisons. Its corrections go through the same transaction. That keeps
changes to lighting, blocking and scripts visible to later queries.

### Writing code back without a handler for every request

Define inverses by **representation and operation**. A scalar replacement, insertion
in a collection, retargeted reference or edited expression has rules for the relevant
dialect constructs. Compose those rules along the stored derivation. An autumn edit
selects leaf-producing materials by meaning and changes their palette. It must find
consumers, rebuild derived shader objects and protect unrelated wood and cloth. The
inverse knows how to replace a value and update its users. It needs no season logic.

| Destination | Required evidence |
|---|---|
| Native Noema | Print and re-read canonical clauses. Compare logical bindings and content IDs. |
| Existing Nyn source | Resolve the changed objects to unambiguous source owners. Apply the dialect inverse, preserve untouched bytes, re-ingest, compare the requested semantics and protected dependencies, compile and run affected scenarios. |
| New implementation on another target | Lower the declared interface, certify or test agreement at the stated scope, and retain the mapping to its Noema definitions. |
| Derived mesh, pose cache or shader | Rebuild from the controlling inputs. Offer an explicit authored override when the format supports one. |

Follow the [writer contract](../design/writers-exact.md) and
[semantic revision design](../design/semantic-revisions.md). An unchanged exact
round trip must reproduce the original bytes from represented facts. A changed
program must realize the requested edit. If two leaves share one constant and only
one should change, offer to split the binding or widen the scope. If neither has a
checked inverse, refuse with the obstructing operation and source path. Never
silently substitute the original file or claim an arbitrary program has a unique
inverse.

## Generating a place that characters can use

Author the cavern around a procession. The player approaches in shadow, sees a
warm slit of clerestory light reflected in the lake, walks a curving raised causeway,
then discovers the full height of the nave. Reserve that first sightline and the
moment the bell is revealed. Those are constraints a generator can preserve when
a designer changes the shape of the cave.

```text
Cavern(seed, boundary, waterLevel, landmarks, constraints)
  -> rock volumes, traversable surfaces, acoustic zones
Cathedral(plan, foundation, proportions)
  -> structure, doors, altar, bell socket, staging marks
Causeway(origin, destination.door, clearance, slope, viewCorridor)
  -> centreline, spans, supports, lanes, rail sockets
District(geometry, roles, calendar)
  -> occupancy, routes, services, procession, encounters
```

Use an explicit dependency graph. Solve landmark and entrance placement before
routing. Check headroom, width, slope, support, collision, path connectivity and
camera clearance against the resulting geometry. If the bridge cannot fit, return
the conflicting segment, required clearance and obstructing surface. A designer
can move the door, permit switchbacks or choose another route. Record that decision.

Take randomness from a named seed and stable keys such as district, building,
bay and purpose. Define tie breaks, numeric policy and generator version. Inserting
a lamp must leave unrelated houses unchanged. Pin individual generated elements
by identity, keep hand edits as typed overrides and flag orphaned overrides when a
parent disappears. Baking a hand-sculpted exception creates an explicit asset with
its own provenance.

The door's **same anchor** supplies the bridge endpoint, path portal, procession
destination and scene marks. Mesh detail may vary by distance. Door identity, collision
and access rules stay stable. Preserve a resident's appointment across region unload
by scheduling the arrival and resolving any intervening obstruction. Check that
coarse and detailed simulation agree on observable events at the handoff. Where
the game cannot establish that agreement, keep the relevant simulation active.

## One performance system for play and cinema

A walk to the bell, a conversation and a directed reveal can reuse the same actor.
Keep a rig-independent description of **what the actor is trying to do** separate
from a particular skeleton and its motion sources.

### A performance vocabulary in Noema

This second example can be committed independently as `staging.nl`. It gives
writers and animators a common way to refer to a role, a destination and a cue.

```noema
module staging.

type $Anchor :: Mark(place: str, role: str).
type $Intent :: Approach(goal: adt($Anchor, []), speed: f32)
              | LookAt(target: adt($Anchor, []))
              | Hold(socket: str, prop: str).
type $Beat :: Beat(actorRole: str, intent: adt($Intent, []), cue: str).
type $Scene :: Scene(beats: map(int, adt($Beat, []))).
entity $beat :: [of(adt($Beat, [])), in(adt($Scene, []), [beats]), code("beat.missing")].
```

The `entity` declaration derives ordinary definitions including `staging.beat.lookup`
and `staging.beat.ids`. The integer key identifies a beat independently of playback
order. The strings in this example are symbolic references. Binding a performance
must resolve them to typed project identities and check units, speed and rig
capabilities before playback. The declaration itself does none of that work.

For example, bind the actor role **heir** to Elara, the place **cathedral** and role
**west door** to the generated entrance, and the cue **after testimony** to the
end of the localized line. Moving the building changes the resolved destination.
Replacing the actor changes the body and stride. Both edits preserve the beat.

The proposed runtime consumes those values through four operations.

```text
plan    (intent, body, nearbySurfaces, previousMotion, step) -> MotionPlan
pose    (plan, clips, rigBinding, previousPose)              -> Pose × Contacts
stage   (beat, roles, anchors, visibility, previousShot)     -> Performance
sample  (performance, localTime, worldObservations)          -> Intents × Shot × Cues
```

### Third-person movement

The player turns uphill on wet steps with a lantern in one hand and an injured leg.
The controller owns collision and accepted displacement. It supplies desired speed,
facing, predicted path and ground samples. Motion tracks gait phase, supporting foot,
contact anchors, momentum and transitions between idle, walk, run, stop and pivot.

- Choose stride and cadence from speed, leg length, slope, injury and load. Blend
  clips at matching contact phases or synthesize a step. Plan the next foothold
  inside reach. Preserve a planted foot in the supporting surface's local frame.
- Place pelvis and centre of mass over the support region. Solve legs, spine, hands
  and gaze with joint limits. Prioritize support and a required grip over a flourish.
  Handle an unreachable grip by stepping closer, changing the action or reporting
  failure. Release a lost support and recover balance.
- Layer breathing, expression, recoil and gesture on named body regions with explicit
  weights and priorities. Retarget by anatomical role, rest transforms and proportions.
  Keep fingers on the lantern handle as the arm swings.
- For a vault or authored move, the clip can propose root displacement. The controller
  sweeps it against collision and returns the accepted motion. Reconcile the pose
  with that result. Never apply both deltas.

Keep gameplay contacts that cause damage or movement on the simulation clock. Visual
interpolation and distant pose simplification cannot change them. Inspect foot
drift, joint-limit violations, penetration, contact discontinuities and input response
on slopes, moving platforms, sharp stops and interrupted actions.

### Dialogue and cutscenes

Bind roles to live actors and staging marks to the current room. A beat specifies
who speaks, who listens, the intended change in attention, required props and when
control can return. A director can replace any generated shot or performance curve.
Keep those choices attached to the beat and role when the cast changes.

| Beat | Performance | Failure policy |
|---|---|---|
| Elara asks about her father | Approach the party, glance at the notebook, hold a two-shot across the altar. | Try a reachable mark or stay in the gameplay camera. |
| The player hands over the book | Align hands to the prop. Commit custody once at the agreed handoff. | If interrupted before transfer, retain the original owner. Afterwards resume with Elara holding it. |
| The bell rings | Turn heads toward the tower, cut on the strike, reveal the lake. | If the bell is gone, select the authored silence beat. |

Use voice timing and semantic markers for gaze, gestures, facial shapes, subtitles
and cuts. A longer localized line stretches the listening beat. Preserve screen
direction, eye lines, visibility and camera collision. Respect accessibility and
player camera constraints. With no face binding, choose body acting and subtitles.
Skipping resolves the remaining mandatory simulation actions in order, stops at
unanswered choices and returns camera and input ownership exactly once.

## Working with Blender and other tools

Make the **editable format a set of Noema types**. Import a character once, bind
its anatomy once and use it from a player controller, a dialogue editor and a
cinematic timeline. An animator can still author a bespoke performance in Blender.
The authoritative representation is chosen per component so that neither editor
silently overwrites the other's work.

| Noema value | Information it must retain |
|---|---|
| `Mesh` and `Surface` | Topology, positions, normals, tangents, UV sets, material slots, textures, colour spaces and bounds. |
| `Skeleton` and `Skin` | Joint identities and hierarchy, local rest transforms, inverse bind transforms, joint indices and normalized weights per vertex. |
| `Rig` and `BodyBinding` | Controls, degrees of freedom, limits, effectors, anatomical roles, sockets, contact surfaces, constraint order and optional face mappings. |
| `Pose`, `Clip` and `Motion` | Local transforms, time base, interpolation, root trajectory, events, morph weights, procedural rules and contact intervals. |
| `Performance` and `Shot` | Actor and prop bindings, marks, timing dependencies, camera transforms, lens, focus, framing and editable overrides. |

A skeleton describes the deforming hierarchy. A control rig can include arbitrary
constraints and scripts. A baked clip can reproduce sampled motion while losing the
controls that produced it. The import report must make those distinctions visible.

### Round trip for a character

1. Ingest a Blender export through a declared format profile. Start with a glTF
   character containing a skinned mesh, a walk, a facial shape and a held prop.
   Record source identities, units, handedness, axes, bind spaces, frame rate and
   exporter version. Reject external path escapes and never run embedded scripts.
2. Validate acyclic parents, finite transforms, weight ranges, bind-pose reproduction
   and monotonic sample times. Convert coordinates consistently across vertices,
   skeleton, animation, cameras and winding. Report scale or shear the target cannot
   represent. Bind feet, hips, head and hands to semantic roles and verify the grip.
3. Author the contact rule, look target and shot in Noema. Export supported channels
   as editable tracks. Offer sampled animation with a stated sampling policy and
   error check for procedural motion. Keep the procedure in Noema. A requested
   editable export of an unsupported constraint fails by name.
4. Reimport after the artist lengthens the forearm. Match persistent IDs against
   the import base. Compare base, artist changes and Noema changes by component.
   Keep an independent shot edit, recompute arm reach and recheck the lantern.
   Flag both sides editing the same rest transform. A missing joint or ambiguous
   match must never silently rebind by array position.

Treat direct Blender integration, USD and FBX as separate adapters with their own
capability tables. Each operation reports whether it preserves editable structure,
bakes evaluated results, retains an opaque dependency or refuses. Test a reference
pose and several motion samples in the receiving tool. Equal-looking samples alone
cannot establish a lossless rig round trip.

The Nyn starting points for ingestion include `libraries/asset/src/model.nyn`
(`nyn.asset.v1`), `engine/character/src/gait.nyn` and `gait_asset.nyn`,
`engine/animation/src/{ik,blend,clip,skin}.nyn` and `engine/camera/src/path.nyn`.
Use their representations and behaviours as comparison cases. Keep the imported
definitions in Noema so a project build can run without an external Nyn checkout.

## One game engine for Nyn and Noema

The engine owns the game loop, world streaming, input, animation playback, audio
and rendering. The game supplies its rules, content and direction. The engine
exposes the same versioned interfaces to both languages.

| Authoring language | How the game reaches the engine |
|---|---|
| Nyn | Compile Nyn game code against the engine interfaces and package its world and assets. |
| Noema | Compile typed definitions against those interfaces and package the same kinds of world and asset data. A native Noema game can build directly without generating Nyn source. |

Writing edited code back to Nyn remains useful when maintaining an existing Nyn
project. It is optional for a game authored in Noema.

To demonstrate the shared interface, load the same district from a Nyn game and
a Noema game. Replay the same walk to the bell and compare the resolved assets,
actor positions, gameplay events and camera frames. In both runs the engine's
native renderer must draw the district.

### Carry the scene all the way to pixels

Both languages supply a typed description of assets, instances, spatial cells,
lights, cameras and dynamic actors. A shared world compiler converts those values
to the engine's native inputs. Both Valley and the cavern should use it. A new
cathedral plan is data for that compiler.

| Existing engine component in the Nyn tree | What the shared engine interface must provide and check |
|---|---|
| `tools/bake_assets` and `engine/bake_dag` | Meshes, textures, material bindings and dependencies for `assets.pak` and `textures.pak`. Verify material and shader references. |
| `tools/bake_placement` | Stable asset references, world transforms and bounds for `instances.pak`. Make placement accept explicit authored instances alongside Valley's tree, rock, kit and cliff rules. |
| `tools/bake_aggregates` | Rebuild affected `cells_L*.pak` and `world.idx` with correct bounds, visibility and level-of-detail transitions. Check the interior from both sides of each cell boundary. |
| Native renderer and live game | Load the same world, camera and lighting. Verify static geometry, shadows, animated skins, held props and camera motion in the paths that actually draw them. |

First reproduce the unchanged Valley through the existing reader. Trace one
selected tree from screen to definition and back through an autumn edit. Then
introduce the cavern. Use interior meshes for the roof, overhangs, layered bridges
and vaulted nave. A single terrain height per horizontal position cannot represent
them. Verify that terrain does not fill the nave, that the ceiling casts shadows,
and that fixtures actually light nearby stone. Emissive surfaces alone are
insufficient evidence of illumination.

Keep the existing reader wherever the format can represent the scene. If a baker,
visibility rule, material or actor path cannot carry a feature, identify that
contract failure. Change the ingested implementation through Noema, version the
interface and check old and new worlds together. Treat moving actors separately
from static aggregates. Collect native captures at the approach, bridge, entrance
and altar, plus a moving shot following a skinned actor across a cell boundary.
Record camera, package hashes, renderer revision, settings and frame indices.
Inspect contact, scale, readability, spatial continuity and the intended reveal.

### Shipping, replay and iteration

Compile from a pinned snapshot through the shared target contract (WG-6288).
A standalone game needs its reachable code, resources, schemas and authorized
services. It should run without the authoring database, Blender or a developer
checkout. Keep a debug mapping from native instructions, GPU work and asset ranges
to the originating rules and values. A crash, missed frame or wrong material should
lead back to an editable definition.

- **Execution.** Use data-parallel map, gather, scan, filter and reduction over
  compact typed data. The compiler chooses CPU, SIMD or GPU placement. Share host
  and shader layouts. Require agreement with the reference semantics, including
  ordered conflict resolution and a specified reduction tree where order matters.
  Keep threads, locks and shared mutable state out of authored rules.
- **Budgets.** Bound per-tick work, allocation, streaming and queues. Reserve
  predictable storage for simulation and pose data. Keep garbage collection pauses
  off the frame path. Define explicit overflow behaviour. A missing decorative
  detail may use a fallback. A missing authoritative collision shape blocks entry.
- **Effects.** Give the shell capabilities for specific input, storage, network,
  audio and rendering operations. Record external results that affect play, including
  elapsed simulation steps and random stream keys. Replay uses recorded inputs.
  Compare state digests at checkpoints and report the first differing command.
- **Reload.** Compute the changed dependency closure. Rebuild affected functions,
  shaders, clips, cells and indexes together. Swap at a safe tick and frame boundary.
  Migrate persistent values, pending commands and live bindings as one operation.
  Retain the previous package on failure.

A checkpoint includes schema and project versions, generated overrides, inventory,
relationship and belief history, pending timers, active dialogue and committed event
IDs. Store enough history to explain durable consequences after compaction. A new
rule can govern future repairs while old repairs retain their recorded costs. A
retroactive rewrite requires a separate campaign fork. Rehearse the migration on
copies of old saves and compare protected facts before changing the active slot.

## What would demonstrate the design

Use one playable story as a test across the boundaries. A player walks into the
cathedral, discovers that Aldren has died, learns his technique, repairs the bell
with stolen metal and hands the notebook to Elara. The bell draws witnesses. A
guard can challenge the theft only if the evidence reaches them. Save during the
handoff, relocate the cathedral in a new revision and resume. The player must see
the new route, hear a contextually valid line and keep exactly one completed repair.

These checks are ordered by what each one needs from the others. They describe
acceptance evidence for the proposal. Workgraph owns scheduling and status.

| Dependency | Demonstration | Failure that must be caught |
|---|---|---|
| Native types and target agreement | Evaluate the repair rule against the table above. Compile the same definition and compare outputs on the named cases. | Swapped constructors, changed cost or a target with an unimplemented primitive. |
| Commands and persistence | Race two crafts for the last metal, retry a reward, save and reload, then replay. Compare custody, events and state hashes. | Duplication, partial consumption or a replay divergence. |
| Story and queries | Kill the smith at different beats, forge testimony, interrupt the handoff and skip the cinematic. Explain each journal entry and accusation. | Leaked knowledge, a dead speaker, a missing alternative or duplicate custody. |
| Generation and asset bindings | Move the door, regenerate, retarget a second body, reimport a changed rig and follow the route in both directions. | Lost overrides, blocked travel, detached prop, foot sliding or a broken bind pose. |
| Inverse and native delivery | Re-ingest written code, compile, bake, load in the game engine and compare pinned shots and traces. Repeat with an ambiguous source edit. | Stale shaders, substituted renderer, invisible interior or an unsupported edit reported as successful. |
| Scale and tooling | Exercise a district with 50 named residents and five factions as an initial fixture. Stream it, migrate a live save and trace one late frame to source. | Lost off-screen consequences, an unbounded reaction cascade or unexplained frame spikes. |
| Generality | Reuse actions, timing, queries, motion and replay for a race with gates, penalties and a replay camera. Omit the narrative libraries. | A dependency on quest, humanoid or cathedral-specific code in the shared runtime. |

Before judging performance, pin hardware, resolution, workload, build mode and
budgets. Record missed frames, frame-time percentiles including p99, slowest-frame
CPU and GPU profiles, peak memory, allocations, streaming stalls and edit-to-visible
latency. Compare previous and proposed builds on the same inputs. Report measured
coverage separately from proofs, and record the actual scenarios behind each claim.

### Decisions to resolve with evidence

- **How much history stays live?** Start with checkpoints plus a causal event log.
  Measure the storage and query cost of preserving old promises, evidence and debts
  before choosing a compaction policy.
- **Where is exact numerical agreement necessary?** Start with reproducible
  simulation and explicit presentation tolerances. Require a demonstration that
  presentation differences cannot flow back into gameplay before relaxing a check.
- **Which rig controls should round-trip first?** Compare real characters with
  different proportions and control conventions. Start with deform joints, skin,
  contacts, clips and sockets. Add editable constraints where the receiving tools
  can preserve their meaning.

The decisive test is a second substantial change made by an author. Move the
cathedral, change who owns it or alter how people reach it. Count the rules, tools
and exporters that needed new code. A domain change handled by existing definitions,
queries, generators and targets is evidence that Noema made the work easier. A new
special-purpose exporter is evidence of a missing abstraction.
