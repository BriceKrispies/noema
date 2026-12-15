# Eidovra expansion brief (owner, 2026-12-12)

Expand the existing Eidovra technical and functional specification to establish Eidovra as a comprehensive, professional, pixel-first art, animation, procedural asset creation, and scene composition application.

Eidovra must retain full classic-editing feature parity while incorporating the additional capabilities specified below. The objective is to eliminate the need for artists and game developers to continually move between separate applications when creating, animating, managing, and exporting pixel-art assets.

Use established capabilities from applications such as Photoshop, Krita, Spine, Blender, PixelOver, Pixel Composer, PixiEditor, SpriteIlluminator, Tiled, LDtk, TexturePacker, Pro Motion NG, Resprite, and Figma as functional references.

Do not merely reproduce their interfaces. Integrate their relevant capabilities into a coherent application designed specifically around pixel art and game asset production.

## 1. Advanced Animation

Specify a unified animation system supporting:

- Traditional frame-by-frame animation.
- Skeletal rigging and hierarchical bone structures.
- Bone constraints.
- Forward and inverse kinematics.
- Automatic keyframe interpolation and tweening.
- Editable animation curves and curve handles.
- Configurable interpolation and easing functions.
- Dope sheet and graph editor views.
- Mesh-based sprite deformation.
- Mesh weight painting.
- Animation blending and transitions.
- Animation state machines.
- Timeline-based animation events and markers.
- Audio tracks with waveform visualization.
- Audio synchronization and timeline scrubbing.
- Nested and independently looping animations.
- Reusable animation clips.
- Character skins and interchangeable equipment.
- Editable motion paths.
- Keyframeable position, rotation, scale, opacity, visibility, and effect parameters.
- Animation retargeting between compatible rigs.
- Baking procedural, skeletal, and interpolated animations into traditional pixel-art frames.
- Manual pixel-level correction of generated animation frames without destroying the source animation.

Traditional frame-by-frame animation and advanced animation techniques must coexist within the same document and timeline. Artists must be able to freely combine them.

## 2. Non-Destructive Editing

Specify a comprehensive non-destructive editing system supporting:

- Adjustment layers.
- Clipping masks.
- Layer masks.
- Group masks.
- Live outlines.
- Live drop shadows.
- Inner and outer shadows.
- Gradient maps.
- Non-destructive color replacement and palette remapping.
- Non-destructive transformations.
- Clone layers that maintain synchronized references to source layers.
- Embedded and externally linked smart objects.
- Reorderable effect and modifier stacks.
- Per-effect enablement, opacity, and masking.
- Editable vector layers rendered through pixel-aware rasterization.
- Editable geometric shapes.
- Editable text layers.
- Non-destructive cropping.
- Reusable effect presets.
- Explicit baking and rasterization of non-destructive content.

Repeated transformations must not introduce cumulative degradation. Original source data must remain intact until the user explicitly commits a destructive operation.

Effects and transformations must respect pixel boundaries, indexed color modes, transparency, palette constraints, and the intended pixel resolution.

## 3. Procedural Asset Creation and Visual Effects

Specify an integrated, visual, node-based procedural asset creation system supporting:

- Image-processing graphs.
- Procedural texture generation.
- Procedural material generation.
- Noise generation.
- Mathematical and logical operations.
- Color and palette operations.
- Geometric shape generation.
- Image sampling and transformation.
- Particle systems.
- Fluid simulation.
- Procedural terrain generation.
- Procedural vegetation generation.
- Procedural fire, smoke, explosions, sparks, weather, water, and magical effects.
- Parameterized asset generation.
- Exposed user-configurable graph parameters.
- Deterministic, seeded randomization.
- Controlled generation of asset variations.
- Custom shader nodes.
- Custom reusable procedural nodes.
- Nested graphs and reusable node groups.
- Procedural animation.
- Seamless animation loops.
- Animation of individual graph parameters.
- Live graph previews.
- Graph debugging and intermediate-output inspection.
- Reusable procedural asset and effect libraries.
- Baking procedural output into editable layers, sprites, tilesets, and animation frames.

Procedural assets must retain their underlying generation definitions while permitting manual artistic modifications.

Procedural creation must be deterministic given identical inputs, seeds, parameters, and evaluation environments.

## 4. 3D-Assisted Pixel Art

Specify an integrated 3D workspace specifically designed to facilitate pixel-art and 2.5D asset production.

Support:

- Importing existing 3D models.
- Basic 3D geometry creation and editing.
- Object hierarchies.
- Object transformations.
- Geometry modifiers.
- Material creation and editing.
- Texture assignment.
- 3D skeletal animation.
- Orthographic cameras.
- Perspective cameras.
- Configurable isometric camera projections.
- Reusable camera presets.
- Pixel-art-specific rendering.
- Palette-constrained rendering.
- Configurable pixel resolution independent of viewport resolution.
- Pixel-aware lighting and shading.
- Pixel-aware outlines.
- Dithering.
- 3D reference layers for manual drawing and tracing.
- Baking rendered geometry into editable pixel-art layers.
- Baking 3D animations into sprite sheets.
- Automatic generation of directional sprites, including four-directional and eight-directional character sets.
- Arbitrary configurable directional rendering.
- Mixed 2D and 3D scene composition.
- Depth-aware compositing and object occlusion.
- Manual correction of rendered pixel-art output.

The 3D workspace must complement the pixel-art editor rather than operate as an unrelated application.

Artists must be able to retain editable 3D source assets, modify their properties, regenerate their pixel-art representations, and preserve independently authored artistic corrections.

## 5. Lighting and Material Maps

Specify an integrated lighting and material authoring system supporting:

- Normal map painting and editing.
- Height map painting and editing.
- Depth maps.
- Emission maps.
- Roughness maps.
- Metallic maps.
- Ambient occlusion maps.
- Custom material channels.
- Automatic generation of supporting material maps.
- Synchronized editing of related texture channels.
- Channel-specific drawing and visualization modes.
- Real-time lighting previews.
- Point lights.
- Directional lights.
- Spotlights.
- Ambient lighting.
- Configurable light colors and intensities.
- Light attenuation.
- Dynamic shadow casting.
- Animated lighting properties.
- Lighting interactions between independent scene objects.
- Lighting interactions between 2D and 3D assets.
- Baking lighting and shadows into traditional pixel art.
- Exporting individual material channels.
- Exporting synchronized sprite sheets and material-map atlases.

The artist must be able to preview an asset under different lighting conditions without permanently changing its original artwork.

Lighting must support deliberate pixel-art aesthetics rather than forcing smooth, photorealistic rendering.

## 6. Scene Composition and Environment Creation

Specify a dedicated scene composition and environment editing system supporting:

- Hierarchical scene objects.
- Independently editable scene assets.
- Shared asset instances.
- Nested scenes.
- Reusable scene templates.
- Per-instance property overrides.
- Orthogonal tilemaps.
- Isometric tilemaps.
- Hexagonal tilemaps.
- Multiple grid configurations.
- Multiple tilemap layers.
- Automatic terrain transitions.
- Rule-based tile placement.
- Automatic tile adjacency resolution.
- Weighted tile variants.
- Procedural object placement.
- Seeded asset scattering.
- Vegetation and environmental decoration placement.
- Collision shape editing.
- Object metadata and custom properties.
- Parallax layers.
- Configurable depth ordering.
- Depth-aware occlusion.
- Object alignment and distribution.
- Grid and object snapping.
- Scene-level lighting.
- Scene-level particle systems.
- Scene-level animation.
- Animated cameras.
- Independently animated scene objects.
- Scene playback and preview.
- Rendering complete scenes into images, animation sequences, and sprite sheets.
- Exporting structured scene data for external game engines.

Artists must be able to construct complete 2D and 2.5D environments, isolate any individual asset, edit and animate it independently, and immediately observe those changes reflected throughout its containing scenes.

Assets must remain independently reusable rather than becoming inseparable components of a flattened scene.

## 7. Project-Wide Asset Management

Specify a comprehensive project and asset management system supporting:

- Project-level asset browsers.
- Hierarchical asset organization.
- Asset collections.
- Asset thumbnails and previews.
- Asset tagging.
- Asset search and filtering.
- Cross-document asset references.
- Shared asset definitions.
- Global project palettes.
- Shared brushes.
- Shared effect presets.
- Shared procedural graphs.
- Shared materials.
- Shared animation libraries.
- Shared character rigs.
- Asset variants.
- Inherited asset properties.
- Reusable asset templates.
- Dependency tracking.
- Reverse dependency inspection.
- Identification of unused assets.
- Missing-reference detection and repair.
- Visual asset version history.
- Visual comparison between asset revisions.
- Restoration of previous asset revisions.
- Project-wide batch operations.
- Persistent export profiles.
- Automated export pipelines.
- Multi-document texture atlas generation.
- Sprite sheet packing, trimming, extrusion, and padding.
- Synchronized material-map atlas generation.
- Export validation.
- Configurable asset naming conventions.
- Live synchronization with external game engines.
- Automatic detection of external asset modifications.

Changes to shared assets must propagate correctly to all referencing documents and scenes.

Project-wide operations must be transactional, undoable, and capable of reporting their affected assets before execution.

## 8. Professional Pixel-Art Utilities

Specify specialized tools for professional pixel-art production, including:

- Real-time patterned dithering brushes.
- Configurable dithering patterns.
- Custom dithering pattern creation.
- Automatic palette ramp generation.
- Palette harmonization.
- Palette analysis.
- Palette optimization.
- Palette compliance validation.
- Color cycling animation.
- Configurable retro hardware graphics constraints.
- Validation against console-specific palette, tile, sprite, and resolution restrictions.
- Animation painting with automatic frame advancement.
- Drawing timelapse recording and playback.
- Bitmap font creation and editing.
- Glyph spacing and font metrics.
- Bitmap font atlas export.
- Floating reference image boards.
- Multiple simultaneously visible reference images.
- Reference image organization.
- Pressure-sensitive stylus input.
- Configurable stylus pressure curves.
- Touch input.
- Configurable touch gestures.

These utilities must integrate with existing drawing, animation, palette, and project management systems rather than exist as isolated tools.

## 9. Complete Programmatic Access and MCP Integration

Every meaningful Eidovra capability must be accessible programmatically.

Specify a comprehensive MCP interface that allows external AI agents to:

- Discover available capabilities and their contracts.
- Inspect application state.
- Inspect project structure.
- Query asset definitions and dependencies.
- Query document contents.
- Create and modify documents.
- Perform pixel-level drawing operations.
- Manipulate selections and transformations.
- Create and modify layers, masks, and effects.
- Create and modify palettes.
- Construct and modify animation timelines.
- Create and manipulate skeletal rigs.
- Create and manipulate procedural graphs.
- Create and manipulate 3D assets.
- Create and manipulate lighting and material maps.
- Construct and modify complete scenes.
- Inspect and modify project assets.
- Render previews.
- Capture viewport output.
- Inspect intermediate rendering results.
- Validate artwork against explicit constraints.
- Execute batch operations.
- Perform exports.
- Inspect operation errors and diagnostics.
- Undo and redo operations.
- Group operations into atomic transactions.

MCP must provide structured, semantic access to the underlying application model rather than rely on simulated mouse clicks, keyboard input, or screenshots to manipulate application state.

All programmatic operations must use the same underlying operation semantics as the graphical interface. The graphical interface must not possess privileged editing capabilities unavailable through the programmatic interface.

Specify capability discovery, structured operation schemas, preconditions, postconditions, transactional behavior, permissions, validation, diagnostics, and efficient bulk operations.

## 10. Unified Application Semantics

The preceding capabilities must not be designed as independent feature silos.

Specify their interactions explicitly.

For example, an artist must be able to:

1. Create a character through traditional pixel drawing, procedural generation, or 3D rendering.
2. Construct a skeletal rig for the character.
3. Create multiple animations using skeletal and frame-by-frame techniques.
4. Define interchangeable weapons, armor, and clothing.
5. Add non-destructive effects and material maps.
6. Generate multiple directional sprite sets.
7. Instantiate the character throughout several scenes.
8. Modify the original character and observe changes propagate to dependent assets.
9. Retain intentional per-instance and per-frame artistic overrides.
10. Preview the character under different scene lighting conditions.
11. Export all required artwork, animations, material maps, and metadata through a persistent export profile.
12. Perform the entire workflow through either the graphical interface or MCP.

Define authoritative source data, derived data, references, inheritance, overrides, evaluation order, invalidation, dependency propagation, caching, baking, serialization, and undo semantics.

Explicitly resolve how manually authored pixel corrections interact with changes to their procedural, skeletal, or 3D source data. Changes to source data must never silently destroy manually authored artwork.

## 11. Professional Frontend and User Experience

Expand the existing frontend specification to accommodate all new capabilities within a coherent, professional application interface.

Specify:

- Dedicated drawing, animation, rigging, procedural graph, 3D, material, scene composition, and asset management workspaces.
- Dockable and resizable panels.
- Multiple simultaneous viewport types.
- Tabbed documents and editors.
- Context-sensitive property inspectors.
- Hierarchical object and layer browsers.
- Advanced timelines.
- Animation curve editors.
- Node graph editors.
- Asset browsers.
- Material channel inspectors.
- Lighting controls.
- Global search and command palette.
- Customizable keyboard shortcuts.
- Configurable workspace layouts.
- Persistent workspace preferences.
- Context menus.
- Tool settings.
- Visual operation feedback.
- Progress and cancellation controls for expensive operations.
- Accessible diagnostics and error presentation.

Maintain a restrained, professional, visually consistent application aesthetic.

Do not overload the default drawing workspace with controls for unrelated capabilities. Specialized workspaces must expose the tools relevant to their respective workflows while preserving consistent navigation, terminology, interaction patterns, and shared application state.

Traditional pixel drawing must remain immediately accessible and must not become more cumbersome because of the expanded feature set.

Preserve the existing desktop and browser requirements. Specify platform-specific considerations without unnecessarily fragmenting the application architecture.

## 12. Architectural Requirements

Preserve and enforce Eidovra's existing architectural constraints, including its Rust implementation and purely functional core.

Define application behavior through explicit data models, state transitions, operation contracts, and deterministic evaluation wherever applicable.

Keep I/O, platform interactions, GPU execution, persistence, and other unavoidable effects at clearly defined architectural boundaries.

Establish shared foundational representations and operation semantics across the application. Do not independently implement overlapping functionality for each workspace.

Ensure that the expanded architecture supports:

- Deterministic operation evaluation.
- Transactional document modifications.
- Consistent undo and redo.
- Incremental computation.
- Dependency-aware invalidation.
- Efficient caching.
- Background computation.
- Operation cancellation.
- Large projects.
- Large animation timelines.
- Efficient GPU resource utilization.
- Bounded memory consumption.
- Crash recovery.
- Versioned persistence.
- Backward-compatible document evolution.
- Preservation of existing classic sprite import and export compatibility.

Specify measurable performance requirements, workload assumptions, and resource budgets.

Define how richer Eidovra documents are exported into formats that cannot represent all Eidovra capabilities. Loss of information must be explicitly reported and never silently occur.

## 13. Specification Expansion and Validation Process

Inspect the entire existing Eidovra specification before making modifications.

Use specialized subagents to investigate, deepen, integrate, and validate the requirements across all affected subsystems.

Assign explicit ownership of specification sections to prevent conflicting concurrent modifications.

For every capability, specify:

- Functional behavior.
- Domain concepts and terminology.
- Authoritative data representations.
- State transitions.
- Supported operations.
- Preconditions and postconditions.
- Invariants.
- Interaction with other capabilities.
- Persistence and serialization.
- Undo and redo behavior.
- Error handling.
- Edge cases.
- Performance requirements.
- Graphical interface behavior.
- Programmatic and MCP contracts.
- Acceptance criteria.
- Testable behavioral examples.

Use established professional applications as references when clarifying expected behavior.

Integrate new requirements into the existing authoritative specification. Consolidate overlapping requirements rather than creating duplicate definitions. Maintain a single authoritative definition for every domain concept, operation, invariant, and interface.

Do not expand the specification merely to increase its size or granularity. Every addition must materially reduce ambiguity, resolve an architectural question, define observable behavior, or establish a verifiable requirement.

Conduct adversarial cross-subsystem reviews to identify:

- Contradictory requirements.
- Missing operations.
- Undefined terminology.
- Incompatible data models.
- Circular dependencies.
- Ambiguous ownership.
- Inconsistent undo semantics.
- Destructive interactions.
- Unspecified evaluation ordering.
- Missing programmatic capabilities.
- Unrealistic performance requirements.
- Unreachable or incomplete frontend workflows.

Maintain a traceability matrix connecting every requested capability to its authoritative specification, frontend behavior, programmatic interface, and acceptance criteria.

Do not consider the work complete until every capability in this prompt is accounted for, integrated, and verifiable.

Do not implement application code during this task. The deliverable is the complete, coherent, implementation-ready Eidovra specification.

Eidovra must ultimately be a professional, integrated pixel-art production environment encompassing drawing, animation, procedural generation, 3D-assisted artwork, lighting, environment composition, asset management, and automation, without sacrificing the simplicity and precision that make classic pixel editors effective.
