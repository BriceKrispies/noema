# Source brief

The owner's original request, verbatim. Product requirements in `requirements/product.md` trace to its numbered sections. This file is quoted source material: identifier and phrase validation do not apply to it.

---

Complete System Specification — Agent-Native 2.5D Pixel Art Asset Synthesis Studio
Make in c:/dev/eidovra
1. Objective

Design and produce a complete, exhaustive, internally consistent technical, functional, architectural, mathematical, and user experience specification for an agent-native 2.5D pixel art asset synthesis and editing application.

The application shall combine:

- Full classic-editing functional feature parity.
- Procedural pixel art asset synthesis.
- Semantic and anatomical asset generation.
- Skeletal rigging and inverse kinematics.
- Physically responsive and deformable assets.
- Frame-based, skeletal, and procedural animation.
- Layered 2.5D environment synthesis.
- Interactive physics experimentation.
- Professional manual asset editing.
- Engine-independent asset compilation and export.
- Comprehensive MCP integration.
- Native desktop and browser execution.

This is not an image generation application. It is a general-purpose structured asset synthesis, manipulation, simulation, rendering, and compilation environment, with 2.5D pixel art as its primary artistic representation.

The system generates structured objects that can be rendered, edited, animated, simulated, inspected, and exported.

The specification must be sufficiently complete that independent implementation agents can implement individual subsystems without making undocumented architectural, behavioral, visual, or product decisions.

Do not begin implementing the application. Your deliverable is the complete specification.

2. Non-negotiable technical requirements

The entire application shall be implemented in Rust.

Use:

- Rust for all application logic.
- wgpu for GPU rendering and compute.
- egui for the application interface.
- eframe for native and browser application hosting.
- WebAssembly for browser execution.
- WGSL for GPU shader programs.
- Rust-native serialization, persistence, and networking libraries.

Native desktop and browser builds must share the same application logic, domain model, rendering architecture, and user interface implementation.

Do not introduce React, TypeScript, handwritten JavaScript application logic, Electron, or a separate browser frontend. Generated WebAssembly bindings and minimal platform bootstrap files are permitted exclusively as infrastructure.

Research and verify the capabilities and limitations of the selected technologies. Specify how platform limitations are handled without silently removing required functionality.

Purely functional architecture

The application must be designed around a strictly functional core.

All domain operations shall be expressed as pure transformations of explicit input data into explicit output data.

The canonical application transition model shall be:

"transition(state, command) -> Result<(new_state, effects), error>"

External effects shall be represented as data and executed exclusively by designated boundary adapters.

The domain architecture shall prohibit:

- Global mutable state.
- Ambient authority.
- Hidden dependencies.
- Interior mutability.
- Mutable references in domain APIs.
- In-place domain state mutation.
- Implicit randomness.
- Implicit time dependencies.
- Uncontrolled side effects.
- Stateful service objects.
- Business logic inside UI event handlers.
- Business logic inside infrastructure adapters.
- Platform-specific logic inside the functional core.

Randomness must originate from explicit seeds. Time must be supplied explicitly. Simulation must advance through explicit state transitions.

The UI, GPU, operating system, persistence, networking, and other inherently effectful interfaces shall be isolated behind minimal boundary adapters.

Specify enforceable architectural restrictions, dependency rules, static analysis, compile-time checks, and automated tests that prevent violations of this architecture.

Use structurally shared immutable data, incremental computation, and functional caching models to maintain performance without compromising the architecture.

3. Fundamental design philosophy

Everything is data.

Assets, generators, geometry, pixels, materials, palettes, rigs, animations, constraints, physical properties, scenes, tools, commands, preferences, layouts, export configurations, and art direction shall be represented as explicit, serializable data.

An asset must not fundamentally be a PNG.

An asset is a structured semantic object from which one or more visual, physical, animated, and runtime representations can be derived.

The system shall distinguish between:

- Authored source data.
- Procedurally generated data.
- Manual modifications.
- Derived representations.
- Simulation state.
- Rendered outputs.
- Compiled exports.

Specify the ownership, lifecycle, identity, dependencies, versioning, invalidation, and persistence of every category.

Avoid unnecessary complexity. Every abstraction must have a concrete responsibility and a justified existence.

4. Subagent orchestration and recursive specification deepening

Act as the principal systems architect and specification integrator.

Spawn parallel specialist subagents responsible for:

1. Core architecture and functional programming discipline.
2. Canonical data model and document representation.
3. Procedural synthesis language and execution model.
4. Geometry and spatial representation.
5. Pixel rendering and art direction.
6. Classic-editing feature parity.
7. Skeletal articulation and inverse kinematics.
8. Physics and deformation.
9. Animation systems.
10. Environment and biome synthesis.
11. Export formats and game engine interoperability.
12. MCP and headless automation.
13. Native and WebAssembly platform architecture.
14. Frontend architecture and application shell.
15. User experience, visual design, and interaction design.
16. Persistence, history, and revision management.
17. Performance and incremental computation.
18. Security and capability isolation.
19. Verification, testing, and formal correctness.
20. Independent adversarial architectural review.

Each specialist shall produce specification documents within its assigned domain.

After each initial specification is produced, spawn independent reviewers to identify:

- Ambiguous terminology.
- Unspecified behavior.
- Missing algorithms.
- Missing data structures.
- Undefined invariants.
- Unhandled edge cases.
- Implicit implementation decisions.
- Incomplete interaction behavior.
- Contradictions between subsystems.
- Unspecified failure behavior.
- Performance hazards.
- Platform incompatibilities.
- Violations of functional architecture.
- Missing acceptance criteria.
- Unverifiable requirements.

Assign the discovered deficiencies to further subagents for resolution.

Repeat this process recursively.

Do not merely have agents increase document length. Every deepening pass must eliminate concrete ambiguity, establish verifiable behavior, or resolve an identified architectural deficiency.

Maintain a centralized specification deficiency registry containing:

- Unique deficiency identifier.
- Affected specification documents.
- Description.
- Severity.
- Responsible subsystem.
- Required resolution.
- Resolution evidence.
- Review status.

Reviewers must not approve their own work.

Continue performing independent deepening and adversarial review passes until the specification completion criteria are satisfied.

Use parallel execution aggressively. Do not create artificial dependencies between agents whose work can be performed independently.

The principal architect retains responsibility for consistency across the entire specification. Subagents must not independently introduce competing architectures or incompatible data representations.

5. Canonical asset representation

Specify a unified, extensible asset representation supporting:

- Stable identities.
- Semantic components.
- Hierarchical relationships.
- Local and global coordinate systems.
- Transformations.
- Planar and volumetric geometry.
- Pixel surfaces.
- Materials and procedural patterns.
- Skeletons.
- Joints.
- Skinning weights.
- Attachment sockets.
- Collision geometry.
- Physical constraints.
- Animation channels.
- Simulation parameters.
- Rendering layers.
- Occlusion and depth.
- Manual overrides.
- Procedural dependencies.
- Export metadata.

The representation must accommodate creatures, characters, vegetation, terrain, structures, objects, effects, and entire environments without requiring fundamentally incompatible asset architectures.

Specify precise Rust data structures, algebraic data types, identifiers, units, coordinate conventions, invariants, serialization formats, and validation rules.

Specify how references remain valid across editing, regeneration, duplication, deletion, import, export, and document revision.

6. Procedural synthesis system

Design a general-purpose composable asset synthesis language and execution kernel.

Support reusable operations for:

- Shape construction.
- Branching.
- Extrusion.
- Tapering.
- Segmentation.
- Subdivision.
- Articulation.
- Mirroring.
- Symmetry.
- Scattering.
- Repetition.
- Noise.
- Displacement.
- Pattern generation.
- Constraint application.
- Attachment.
- Deformation.
- Material assignment.
- Rasterization.
- Conditional generation.
- Semantic composition.

Generators shall be deterministic, serializable, composable, inspectable, versioned, and independently testable.

Specify the synthesis language's grammar, type system, semantics, evaluation model, dependency graph, validation, termination controls, resource limits, and error reporting.

Specify domain-specific generation grammars for:

- Humanoid characters.
- Quadrupedal creatures.
- Bipedal creatures.
- Birds.
- Fish.
- Insects.
- Reptiles.
- Fictional anatomies.
- Trees.
- Bushes.
- Grass.
- Flowers.
- Roots and vines.
- Rocks.
- Terrain formations.
- Water.
- Buildings.
- Environmental props.
- Particle and atmospheric effects.

The system shall support generating families of related assets with controlled variation and shared artistic characteristics.

Support incremental regeneration of affected components without unnecessarily regenerating unrelated components.

7. Pixel art rendering and art direction

Design a dedicated pixel art rendering architecture rather than relying on conventional 3D rendering at low resolution.

Specify:

- Orthographic and 2.5D projection.
- Pixel-grid alignment.
- World-space pixel density.
- Pixel-perfect scaling.
- Palette quantization.
- Indexed color.
- RGBA color.
- Color ramps.
- Ordered and procedural dithering.
- Discrete shading bands.
- Silhouette preservation.
- Outlines.
- Surface patterns.
- Texture synthesis.
- Depth ordering.
- Transparency.
- Occlusion.
- Lighting.
- Atmospheric perspective.
- Shadows.
- Temporal pixel stability.
- Camera movement and zoom.
- Rasterization of articulated and deformable geometry.

Create a project-level art direction data model defining the visual language shared by generated and manually authored assets.

Use the supplied reference images, when available, as the initial visual target: detailed natural environments, patterned creatures, small characters relative to environmental scale, layered vegetation, muted natural palettes, and deliberate dithering.

The architecture must not be restricted to that particular art style.

Specify objective visual constraints, validation metrics, reference scenes, and golden-image testing.

Distinguish measurable artistic constraints from subjective visual judgment.

8. Complete classic-editing feature parity

Research and establish a versioned feature-parity baseline from official reference-editor documentation, format specifications, and publicly available feature descriptions.

Create an exhaustive feature traceability matrix.

Do not treat this section as a superficial checklist.

Specify every required tool and operation, including:

- Drawing and painting tools.
- Pixel-perfect drawing.
- Erasers.
- Brushes.
- Custom brushes.
- Pressure-sensitive input.
- Lines and geometric shapes.
- Fill tools.
- Gradients.
- Shading tools.
- Symmetry.
- Selection tools.
- Magic wand.
- Masks.
- Clipboard operations.
- Pixel transformations.
- Rotation and scaling.
- RotSprite-compatible transformations.
- Color replacement.
- Palette editing.
- Indexed color operations.
- Layer types.
- Layer groups.
- Layer blending.
- Reference layers.
- Animation frames.
- Cels.
- Linked cels.
- Frame tags.
- Onion skinning.
- Animation timelines.
- Tilemaps.
- Tilesets.
- Slices.
- Guides.
- Grid systems.
- Preview windows.
- Sprite sheet generation.
- Import and export.
- Keyboard shortcuts.
- Undo and redo.
- Preferences.
- Multiple open documents.

Identify additional features through the parity audit and include them in the specification.

For every operation, specify its inputs, outputs, algorithms, user interaction, state transitions, undo behavior, edge cases, error handling, MCP representation, and acceptance tests.

Reimplement required functionality independently in Rust. Respect the licensing restrictions of reference implementations and third-party assets.

9. Non-destructive editing

Procedural generation and manual editing must coexist within the same document.

Support manual modifications in:

- Pixel space.
- Surface space.
- Bone-local space.
- Object space.
- World space.

Specify how manual edits survive procedural regeneration, geometry modifications, animation, deformation, and changes to art direction.

Support destructive raster editing where the user explicitly requests it.

When a manual modification cannot be reconciled with regenerated geometry, preserve the modification and expose a resolvable conflict rather than silently discarding it.

Specify dependency tracking, override precedence, conflict detection, conflict resolution, bake operations, and reversible transformations.

10. Articulation and inverse kinematics

Specify automatic and manual creation of:

- Skeleton hierarchies.
- Bones.
- Joints.
- Joint limits.
- Rest poses.
- Bind poses.
- Skinning weights.
- IK chains.
- IK targets.
- Pole targets.
- Foot contact points.
- Attachment sockets.
- Collision proxies.
- Anatomical constraints.

Generated creatures must be structurally capable of being animated by an external game engine.

Specify forward kinematics, inverse kinematics, constraint evaluation, skinning, retargeting, procedural locomotion, and validation.

Support arbitrary generated anatomies rather than assuming humanoid skeletons.

Specify how articulated assets maintain intentional pixel art appearance throughout movement.

11. Physics and deformation

Design a reusable physics representation supporting:

- Rigid bodies.
- Articulated bodies.
- Flexible beams.
- Particle chains.
- Springs.
- Constraints.
- Deformable meshes.
- Collision volumes.
- Displacement fields.
- Anchored structures.

Support interactive simulation of:

- Wind bending trees.
- Wind moving grass.
- Hair reacting to motion and wind.
- Bushes reacting to character movement.
- Clothing deformation.
- Flexible tails.
- Hanging vines.
- Falling branches.
- Water displacement.
- Contact forces.
- Gravity.
- Impulses.
- Drag.
- Damping.
- Elastic recovery.

Specify mathematical models, solver algorithms, integration methods, timestep handling, numerical stability, collision detection, constraint ordering, deterministic execution boundaries, and performance scaling.

The application must provide an interactive physics sandbox where users and MCP agents can apply forces, move colliders, manipulate attachment points, inspect simulation state, and reset simulations.

Support recording and replaying simulation experiments.

Distinguish preview simulation, baked simulation, and runtime-exportable physical descriptions.

12. Animation system

Unify:

- Traditional frame-by-frame pixel animation.
- Skeletal animation.
- Keyframe animation.
- Procedural animation.
- Physics-driven animation.
- Morphing and deformation.
- Animation blending.
- Animation events.
- Animation curves.
- Animation layers.
- Animation state machines.

Specify how these animation systems compose, interact, and resolve conflicting animation channels.

Support timeline editing, curve editing, onion skinning, scrubbing, playback, recording, looping, retargeting, and baking.

Every animation must be inspectable, editable, reproducible, and exportable.

13. Environment and scene synthesis

Design a scene representation supporting continuously positioned assets in 2.5D space.

Support:

- Terrain.
- Elevation.
- Biomes.
- Vegetation distribution.
- Ecological generation rules.
- Water.
- Geological formations.
- Atmospheric effects.
- Parallax.
- Lighting.
- Foreground and background composition.
- Occlusion.
- Interactive environmental objects.
- Collision.
- Environmental physics.
- Large-scale repeated vegetation.
- Spatial indexing.
- Instancing.
- Level-of-detail policies.
- Visibility culling.

Do not hardcode the system into a fixed number of rendering layers.

Allow arbitrary scene depth and configurable partitioning into exported layers.

Support inspection and editing of individual generated objects within an environment without requiring regeneration of the entire environment.

Specify how large environments remain performant during editing, simulation, and rendering.

14. Professional frontend and application design

Treat the frontend as a major independent system requiring the same specification depth as the synthesis, rendering, and simulation kernels.

The application must feel like a mature professional desktop creative tool.

It must not resemble a generic web dashboard, mobile application, or AI-generated administrative interface.

Use a restrained, cohesive visual language inspired by professional digital content creation tools.

Application shell

Specify a complete application shell containing:

- Native operating system application window.
- Browser-hosted equivalent application workspace.
- Title bar.
- Main menu bar.
- Context-sensitive toolbars.
- Dockable panes.
- Resizable split panels.
- Tabbed documents.
- Tabbed pane groups.
- Collapsible panels.
- Floating panels within the application workspace.
- Context menus.
- Status bar.
- Command palette.
- Modal dialogs.
- Non-blocking notifications.
- Progress reporting.
- Workspace presets.
- Persistent workspace layouts.
- Fullscreen editing modes.

Specify precise behavior for docking, dragging, resizing, reordering, closing, restoring, and focusing panels.

Main menus

Provide complete hierarchical menu specifications for:

- File.
- Edit.
- View.
- Image.
- Layer.
- Select.
- Sprite.
- Generate.
- Geometry.
- Rig.
- Animation.
- Physics.
- Scene.
- Tools.
- Window.
- Settings.
- Help.

Every menu action must correspond to a canonical application command.

Specify enabled and disabled states, checked states, keyboard shortcuts, contextual availability, and command descriptions.

Editing workspaces

Design complete workspaces for:

- Pixel editing.
- Procedural synthesis.
- Asset variations.
- Geometry editing.
- Skeletal rigging.
- Animation.
- Physics experimentation.
- Material and palette editing.
- Scene composition.
- Art direction.
- Export and compilation.
- MCP activity and inspection.

Each workspace must have a deliberate default panel arrangement and task-specific tools.

Users must be able to customize and persist workspace layouts.

Panels and inspectors

Specify individual panels for:

- Asset browser.
- Project explorer.
- Document hierarchy.
- Layer hierarchy.
- Scene hierarchy.
- Generator graph.
- Generation parameters.
- Properties inspector.
- Transform inspector.
- Geometry inspector.
- Skeleton hierarchy.
- Joint constraints.
- IK targets.
- Physics parameters.
- Materials.
- Palettes.
- Brushes.
- Selection properties.
- Animation timeline.
- Animation curves.
- Frame and cel management.
- Tilesets.
- Art direction.
- Export settings.
- Revision history.
- Diagnostics.
- Performance profiling.
- MCP operations.
- Agent-generated changes.

Each panel specification must define its layout, data source, controls, interaction behavior, selection synchronization, empty states, loading states, error states, contextual actions, and keyboard navigation.

Viewport

Specify a professional interactive viewport supporting:

- Pan and zoom.
- Pixel-perfect zoom levels.
- Orthographic views.
- Perspective inspection of volumetric source geometry.
- Grid overlays.
- Rulers and guides.
- Depth inspection.
- Layer isolation.
- Pixel inspection.
- Geometry overlays.
- Skeleton overlays.
- Joint manipulation.
- IK target manipulation.
- Collision visualization.
- Force visualization.
- Physics interaction.
- Lighting previews.
- Camera controls.
- Selection outlines.
- Transformation gizmos.
- Multiple synchronized views.
- Side-by-side revision comparisons.

Specify exact mouse, keyboard, stylus, trackpad, and touch interaction behavior.

Visual design system

Create a complete application design system.

Specify:

- Typography.
- Font sizes.
- Font weights.
- Iconography.
- Spacing scale.
- Panel dimensions.
- Minimum control sizes.
- Density.
- Border weights.
- Corner radii.
- Color tokens.
- Surface hierarchy.
- Selection colors.
- Hover states.
- Pressed states.
- Focus indicators.
- Disabled states.
- Error and warning states.
- Tooltip appearance.
- Menu styling.
- Tab styling.
- Scrollbar styling.
- Inspector styling.
- Timeline styling.
- Light and dark themes.

Use compact professional controls, strong alignment, subtle borders, clear visual hierarchy, restrained accent colors, and predominantly rectangular surfaces.

Avoid excessive rounded corners, gradients, decorative glow, oversized cards, unnecessary whitespace, and mobile-style controls.

Define actual design tokens and measurements rather than using subjective descriptions such as “make it clean.”

Frontend specification depth

For every significant interface, produce:

- Screen-level layout specification.
- Annotated wireframe.
- Component hierarchy.
- Dimensions and spacing.
- Interaction state diagrams.
- Event-to-command mapping.
- Focus behavior.
- Keyboard behavior.
- Accessibility requirements.
- Responsive resizing behavior.
- Native and browser behavior.
- Acceptance criteria.

Produce complete annotated visual mockups for the major workspaces.

Document their intended final appearance in sufficient detail that implementation agents do not need to independently invent the visual design.

Spawn dedicated frontend subagents to recursively deepen each workspace, panel, interaction system, visual component, and design system.

Spawn separate frontend reviewers to identify usability deficiencies, inconsistent behavior, missing states, poor information hierarchy, excessive complexity, and visual inconsistency.

The frontend specification is incomplete until the major workflows can be followed from beginning to end without encountering unspecified interface behavior.

15. MCP integration and headless operation

The complete application must be operable through MCP.

MCP is a first-class application interface, not an automation wrapper around the graphical interface.

The UI, MCP server, CLI, SDK, and automated testing infrastructure shall use the same underlying command and query APIs.

Every document-level operation exposed to a human must have an equivalent programmatic operation.

Specify MCP tools for:

- Project management.
- Document management.
- Asset synthesis.
- Asset inspection.
- Pixel editing.
- Brush operations.
- Selection.
- Layer management.
- Geometry manipulation.
- Skeleton manipulation.
- Animation.
- Physics.
- Scene composition.
- Art direction.
- Rendering.
- Export.
- Validation.
- Diagnostics.
- Revision management.

Support both high-level semantic operations and individual pixel-level operations.

Specify:

- Tool names and descriptions.
- Input schemas.
- Output schemas.
- Error schemas.
- Resource discovery.
- Capability discovery.
- Batch operations.
- Atomic transactions.
- Dry runs.
- Cancellation.
- Progress reporting.
- Revision preconditions.
- Concurrent agent operation.
- Conflict detection.
- Isolated experimental revisions.
- Permission boundaries.
- Audit history.
- Structured diagnostics.

Agents must be able to retrieve rendered previews, inspect underlying data, compare revisions, run simulations, evaluate results, and iteratively modify their work.

Support headless operation without opening an application window.

Specify native MCP hosting and secure browser-session integration with an external Rust MCP host. Account explicitly for browser sandboxing, process spawning limitations, filesystem restrictions, and network security.

Do not assume that browser WebAssembly can act as an unrestricted native MCP server.

16. Export and asset compilation

Design a general-purpose engine-independent asset compilation architecture.

Initially support PNG export.

The complete specification must additionally define:

- Layered PNG exports.
- Sprite atlases.
- Sprite sheets.
- Animated image exports.
- Depth maps.
- Normal maps.
- Collision masks.
- Material masks.
- Palette exports.
- Skeleton metadata.
- Joint and IK metadata.
- Attachment metadata.
- Skinning weights.
- Deformable geometry.
- Animation clips.
- Physics descriptions.
- Scene descriptions.
- Native editable asset packages.

Specify coordinate conventions, units, attachment origins, identifiers, schema versions, color spaces, texture sampling requirements, and metadata contracts.

Provide an engine interoperability specification describing exactly how an independent game engine reconstructs, renders, articulates, animates, and physically interacts with exported assets.

An engine must not require the full synthesis application merely to consume its compiled assets.

Define a reference consumer contract that demonstrates engine interoperability.

17. Persistence, history, and revision management

Design persistence around explicit versioned documents and reproducible transformations.

Support:

- Undo and redo.
- Command history.
- Transactions.
- Checkpoints.
- Revision branching.
- Revision comparisons.
- Recovery after interruption.
- Autosave.
- Import and export.
- Document migration.
- Dependency tracking.
- Content-addressed derived artifacts.
- Isolated agent experimentation.
- Concurrent editing conflict detection.
- Deterministic command replay.

Specify document formats, schema evolution, failure recovery, transaction boundaries, and storage adapters for native and browser environments.

Do not allow platform-specific persistence concerns to contaminate the domain model.

18. Performance architecture

Specify performance budgets and measurable benchmarks for:

- Application startup.
- Brush responsiveness.
- Viewport rendering.
- Large sprite documents.
- Large animation timelines.
- Generator evaluation.
- Incremental regeneration.
- Physics simulation.
- Large forests.
- Large asset libraries.
- Scene editing.
- Undo history.
- Memory usage.
- GPU memory usage.
- Browser execution.
- MCP batch operations.
- Asset compilation.

Specify functional techniques for structural sharing, spatial indexing, dependency invalidation, incremental evaluation, parallel computation, GPU acceleration, instancing, and caching.

Do not use performance as an excuse to introduce uncontrolled state mutation.

Define the reference workloads and hardware assumptions behind performance requirements.

Do not invent benchmark results.

19. Verification and correctness

Specify the strongest practical correctness guarantees for each subsystem.

Use:

- Rust's type system.
- Algebraic data types.
- Explicit invariants.
- Pure functions.
- Property-based testing.
- Exhaustive testing of finite domains.
- Unit tests.
- Integration tests.
- Golden-image tests.
- Snapshot tests.
- Deterministic replay tests.
- Numerical stability tests.
- Serialization round-trip tests.
- Fuzz testing.
- Cross-platform conformance tests.
- UI interaction tests.
- MCP contract tests.
- Performance regression tests.

Target 100% unit test coverage of the functional domain core, including branch coverage where practical.

Coverage is not a substitute for meaningful correctness properties.

Specify mathematically precise semantics for operations where practical.

Every requirement must have an associated verification method and measurable acceptance criteria.

Define which properties are exact, which are approximate within numerical tolerances, and which require subjective human visual evaluation.

20. Specification organization

Create a clean, structured specification repository.

Use the following organization:

spec/
  README.md
  glossary.md
  architecture/
  requirements/
  domain/
  data-model/
  synthesis/
  geometry/
  raster/
  rendering/
  rigging/
  physics/
  animation/
  environments/
  editor/
  frontend/
    application-shell/
    design-system/
    components/
    workspaces/
    panels/
    viewport/
    interactions/
    accessibility/
    mockups/
  mcp/
  automation/
  persistence/
  export/
  platforms/
  security/
  performance/
  verification/
  reference-scenarios/
  decisions/
  traceability/
  reviews/
  implementation/

Organize each subsystem into focused, independently navigable documents.

Maintain a single authoritative definition for every shared concept. Cross-reference authoritative definitions rather than duplicating them.

Use stable identifiers for requirements, invariants, commands, data types, architectural decisions, acceptance criteria, and tests.

Maintain machine-readable registries for these identifiers and their relationships.

Each subsystem specification must contain:

1. Purpose.
2. Scope.
3. Responsibilities.
4. Explicit non-responsibilities.
5. Dependencies.
6. Data structures.
7. Public interfaces.
8. Functional transformations.
9. Algorithms.
10. State transitions.
11. Mathematical semantics.
12. Invariants.
13. Error behavior.
14. Edge cases.
15. Resource constraints.
16. Platform considerations.
17. Security considerations.
18. Interaction behavior.
19. Testing requirements.
20. Acceptance criteria.

Automatically validate specification references and identify missing, duplicated, or contradictory requirement definitions.

21. Mandatory end-to-end reference scenarios

Fully specify the following workflows from initial user action through final exported output.

Creature synthesis

Generate a patterned quadrupedal creature with articulated limbs, an automatically generated skeleton, collision geometry, and IK targets. Manually modify its coloration, regenerate its anatomy, reconcile the modifications, test its walking animation, and export it for use in an independent game engine.

Interactive vegetation

Generate a tree, bush, and grass. Inspect their structures, modify physical properties, apply wind, move a character collider through the vegetation, observe the physical responses, and export their runtime representations.

Environment synthesis

Generate a layered forest containing trees, bushes, flowers, grass, rocks, terrain, water, atmospheric effects, and interactive creatures. Manually edit individual objects, change the shared art direction, inspect scene depth, and export individual assets and the complete environment.

Traditional pixel art

Create a sprite entirely through manual pixel editing. Use brushes, selections, palettes, layers, frame animation, onion skinning, and sprite sheet export without requiring procedural generation.

Autonomous MCP workflow

An external AI agent generates a family of creatures, retrieves visual previews, inspects their anatomy, corrects visual deficiencies, validates their articulation, simulates locomotion, creates isolated experimental revisions, and exports the accepted assets.

Cross-platform workflow

Open and modify the same project in the native desktop application and browser application. Confirm equivalent domain behavior, document semantics, rendering within specified tolerances, history, and export results.

For each scenario, specify every command, state transition, relevant frontend interaction, failure condition, expected result, and acceptance test.

22. Implementation readiness

After completing the specification, produce an implementation dependency graph.

Identify:

- Foundational data types.
- Architectural boundaries.
- Subsystem dependencies.
- Independently implementable components.
- Integration contracts.
- Verification dependencies.
- Reference scenarios.
- Completion gates.

Define implementation work packages based on cohesive subsystem responsibilities, not arbitrary file counts or human development time estimates.

Do not artificially fragment work that an implementation agent can complete coherently.

Each work package must reference the exact authoritative requirements and acceptance criteria needed to implement it.

Do not begin application implementation.

23. Specification completion criteria

The specification shall not be considered complete merely because all headings contain text.

Completion requires:

- Every functional requirement has a stable identifier.
- Every requirement has verifiable acceptance criteria.
- Every subsystem has defined inputs and outputs.
- Every shared data type has an authoritative definition.
- Every significant operation has defined semantics.
- Every operation has defined error behavior.
- Every architectural boundary is enforceable.
- Every domain operation conforms to the functional architecture.
- Every frontend command maps to the canonical command system.
- Every MCP operation maps to the canonical application interfaces.
- Every major frontend workflow is exhaustively specified.
- Every major workspace has an annotated visual specification.
- Every classic-editing parity requirement is accounted for.
- Every platform limitation has defined handling.
- Every export format has a precise interoperability contract.
- Every reference scenario is fully traceable.
- No unresolved material architectural contradictions remain.
- No unresolved critical or high-severity specification deficiencies remain.
- Independent adversarial reviewers have completed their final review.

Do not conceal unresolved problems to satisfy completion criteria. Explicitly report any remaining blockers and do not label an incomplete specification complete.

24. Execution directive

Begin immediately.

Establish the shared architectural principles, authoritative vocabulary, specification structure, and cross-subsystem contracts.

Spawn the specialist subagents in parallel.

Integrate their outputs into the specification repository.

Continuously spawn independent reviewers and additional deepening agents wherever ambiguity, missing detail, or inconsistency is discovered.

Apply the same rigor to the frontend, user experience, visual design, and interaction specification as to the mathematical and architectural subsystems.

Resolve routine design decisions explicitly and document their rationale. Do not stop to request approval for ordinary architectural decisions.

Do not reduce the project scope because it is ambitious.

Do not substitute an MVP for the complete system specification.

Do not produce a high-level overview and call it a specification.

Do not leave material implementation decisions to future implementation agents.

The final result must be a comprehensive, navigable, internally consistent, implementation-ready specification for a professional, purely functional Rust asset synthesis and editing application that runs natively and in the browser and is fully operable by humans and AI agents through MCP.

Prioritize simplicity, correctness, composability, consistency, extensibility, and deliberate design throughout.
