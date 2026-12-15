# Quarry weekend settings migration

The booking page reads the `fees.weekend_days` setting. Blank entries currently register as Sunday, and several unintended numeric spellings are accepted.

Rename the exported function `weekendDays` in `src/settings.ts` to `parseWeekendDays`. Migrate each identifier that refers to the old name. A plain named import should use the new spelling locally. Preserve explicit local import aliases and explicit public re-export aliases, including downstream uses of those aliases.

Change the function body so each comma-separated token is trimmed with JavaScript string trimming semantics. Accept a token only when the trimmed text is exactly one ASCII digit from 0 through 6. Return a Set of the accepted numbers in first-occurrence order. Empty and malformed tokens contribute nothing. Keep the function signature apart from its new name. Outside the function body and the required identifier replacements, preserve all project bytes, including comments, strings, unrelated names, whitespace and line endings.

Produce an impact report for the **original, pre-edit** first-party TypeScript project (`src/**/*.ts`, including test clients). Consider every call expression whose callee is a plain identifier. Include the call if either of the following conditions holds.

- Its callee resolves to the original exported function, following named import and re-export aliases. Classify it as `target`.
- Its callee spelling begins with the case-sensitive prefix `weekendDay` and it resolves to another declaration. Classify it as `decoy`.

This query concerns the declaration bound to the callee at the call site. Exclude declarations, import and export specifiers, comments, strings and other expressions that are not qualifying calls.

Write a UTF-8 JSON file named `report.json` at the project root. Its sole top-level property must be `calls`, an array with one object per qualifying call and no duplicates. Each object must have exactly five properties:

| Field | Value |
| --- | --- |
| `file` | Project-relative path starting with `src/`, using forward slashes |
| `line` | One-based original line of the callee identifier's first character |
| `column` | One-based original column of that character, counted in UTF-16 code units |
| `callee` | Exact original spelling of the callee identifier |
| `kind` | `target` or `decoy` |

Array order and JSON formatting are immaterial. Submit the edited project and this report. The acceptance check compiles the complete project using its supplied configuration and runs the edited parser and downstream clients in Node. The source tree should contain only the original project files and `report.json`.

The referee records seven pass/fail results. Inventory checks the complete file list. Configuration checks the bytes of `tsconfig.json`. Bindings checks that the old export was removed and that original target identifiers still bind to the renamed export with the required spelling. Source bytes checks all original files outside the permitted edits. Impact report compares every reported field and the complete set of calls with the original TypeScript checker result. Compilation checks the configured project roots, zero diagnostics and emitted file inventory with TypeScript 5.0.2. Runtime exercises the parser contract, public alias and representative downstream paths, including the decoys.
