# Challenge answers

Submit a JSON object with `round` and `answers`. Each answer has `id`, `status`, `answer`, `evidence` and `reason`. Status is `answered`, `unknown` or `refused`. Use JSON null for the answer when status is `unknown` or `refused`.

- Use project-relative POSIX paths, for example `src/catalog.ts`.
- For a declaration, `file` is its originating source file and `name` is its declared name. If requested, `kind` is the **exact TypeScript 5.0.2 SyntaxKind enum member name** for its declaration node, such as `ClassDeclaration`, `MethodSignature` or `TypeAliasDeclaration`. Preserve capitalization.
- An import role has the shape `{"form":"<form>","usage":"<usage>","module":"<written module specifier>"}`.
- A callable or resolved signature has the shape `{"parameters":["type", ...],"result":"type"}`. Use TypeScript's type text, including readonly and tuple brackets. A question requesting raw string literals expects their values without extra quotes.
- A callable whose identity depends on an open runtime parameter can be answered as `{"resolution":"dynamic","target":null}` when established by evidence. For a statically identified function use `{"resolution":"static","target":{"file":"…","name":"…"}}`. An analyst lacking evidence reports status `unknown`.
- A finite dispatch table is an array of `{"key":"…","target":{"file":"…","name":"…"}}`, sorted by key whenever requested.
- Report observable outputs as JSON values. Arrays preserve order. For multiple calls return an array, with one result per supplied invocation; resolved promises use their settled JSON values.
- Source positions, counts, booleans, and nulls use their corresponding JSON types. Diagnostic lists use records `{"file":"…","code":number}` when requested.
- Grading compares every requested field. Representation-only declaration-kind mismatches are separately counted within incorrect assertions.
