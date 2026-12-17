# Noema

Noema holds software as data: typed, checked, content-addressed definitions in Lean, not text files.

## What it is meant to do

- **Ingest any codebase**, in any mix of languages, using each language's own toolchain as the reference.
- **Reproduce it exactly**: the same source files byte for byte, and the same build outputs.
- **Answer questions about it** from its meaning, such as what a value is, where it flows, what a function
  changes, and whether state can be reconstructed, with links back to the source.
- **Change it safely**: refactor it, prove properties of it and emit it to other targets, with each change
  checked.
- **Change the languages themselves**: a language's types, evaluation and compiler are Noema definitions, so
  they can be inspected and redesigned like any other code.
- **Compose new software** from proven parts.

## Why it exists

Code as text can only be searched, not understood. Tools guess at its meaning, and changes are checked
after the fact, if at all. Noema keeps the meaning itself, with evidence for every claim it makes. You can
ask a codebase what it does and get an answer you can trust, and you can change it without losing anything
or breaking what was already true.

More: [`docs/VISION.md`](docs/VISION.md) (direction and decisions), [`docs/SPEC.md`](docs/SPEC.md)
(architecture).

The [game systems proposal](docs/proposals/game-systems.md) describes a shared game engine
for Nyn and Noema, from gameplay rules and procedural animation to Blender interchange
and native rendering.
