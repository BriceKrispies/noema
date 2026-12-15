# Platform tests: embedding

Owner: PLAT. Index: [index.md](index.md). Requirements: [requirements-embedding.md](requirements-embedding.md). Specification: [embedding.md](embedding.md). TEST-PLAT-057 to TEST-PLAT-067 are normative; TEST-PLAT-068 to TEST-PLAT-072 are annex conformance tests of the annex listed in the platform index.

### TEST-PLAT-057 — ABI header, symbols and struct_size
- **Verifies:** AC-PLAT-037.1, AC-PLAT-037.2
- **Method:** static-analysis and unit (compile the header with 3 compilers as C11 and C++17, compare the exported symbol list to the 19 names, run the 18 `struct_size` cases)

### TEST-PLAT-058 — Ownership, threading, time and input
- **Verifies:** AC-PLAT-038.1, AC-PLAT-038.2, AC-PLAT-038.3, AC-PLAT-038.4
- **Method:** integration and property (a counting allocator under the library for the 1,000 cycles; a thread-sanitizer build for the 8-thread run; two editors for the replay of 200 steps; the generators of the four input refusal classes; the 3,000-command queue run)

### TEST-PLAT-059 — No host GPU object, no graphics dependency
- **Verifies:** AC-PLAT-038.5
- **Method:** static-analysis (the crate's dependency list and symbol tables) and a recording environment that fails on any device, window or process creation over 1,000 calls of each function

### TEST-PLAT-060 — Versioning and status mapping
- **Verifies:** AC-PLAT-039.1, AC-PLAT-039.2
- **Method:** exhaustive (the 12 version combinations against the library of version 1.0, `embed.abi_minor` = 0) and integration (the 10 provoking calls and the poisoned-editor check)

### TEST-PLAT-061 — Draw list layout, rules and determinism
- **Verifies:** AC-PLAT-040.1, AC-PLAT-040.2, AC-PLAT-040.3
- **Method:** round-trip (20,000 generated draw lists and 2,000 mutations), property (10,000 clip rectangles and 10,000 pixels against the reference rasterizer) and replay (the 24 steps of `t01` on two editors, the texture protocol checks, the frame-number rule over the 3 traces)

### TEST-PLAT-062 — Frame layout and rasterizer determinism
- **Verifies:** AC-PLAT-041.1, AC-PLAT-041.2
- **Method:** unit (3 sizes, the short-capacity case) and conformance (the 6 golden draw lists rasterized on the 3 host classes, 18 byte comparisons)

### TEST-PLAT-063 — Live canvas stream
- **Verifies:** AC-PLAT-042.1, AC-PLAT-042.2, AC-PLAT-042.3, AC-PLAT-042.4
- **Method:** replay (the 46 steps of the 3 traces against the canonical flattened image, through `eid_canvas_next` and through the socket), round-trip (20,000 messages and 1,000 mutations), property (the 700 damage-plan cases and the 100 random change sequences) and integration (the 7 forced-full scenarios and the 100 injected gaps)

### TEST-PLAT-064 — Mode 1 pairing, loopback and parity
- **Verifies:** AC-PLAT-043.1, AC-PLAT-043.2, AC-PLAT-043.3
- **Method:** integration (the child started 100 times with a recording process table; the token cases with a movable clock; the output capture and string search for the token; the 24-step parity run against mode 2; 20 control-connection losses)

### TEST-PLAT-065 — Mode 2 edit in place and writer lock
- **Verifies:** AC-PLAT-044.1
- **Method:** integration (the 10 strokes of `t01`, 20 save and reopen cycles, 20 lock attempts including one mode 1 child and one mode 2 editor on the same project)

### TEST-PLAT-066 — Trust matrix of the embedding
- **Verifies:** AC-PLAT-045.1
- **Method:** integration (the 4 connections, 700 agent attempts, 200 `cli` and `sdk` attempts, 100 tick runs)

### TEST-PLAT-067 — Reference host, fixtures and the no-engine scan
- **Verifies:** AC-PLAT-046.1, AC-PLAT-046.2, AC-PLAT-046.3, AC-PLAT-046.4, AC-PLAT-047.1
- **Method:** golden-image and static-analysis (the manifest check; `eidovra-embed-ref replay` and `compare` over the 12 draw lists, the 24 step captures and the 6 frames; the dependency list against `forbidden-deps.txt`; 20 runs without a GPU or display; the scan with `engine-names.txt`)

### TEST-PLAT-068 — Annex: the engine pin and its verification
- **Verifies:** AC-PLAT-048.1
- **Method:** integration (the pin record check, the digest and tamper checks over 5 fetches from a local mirror of the pinned archive made once under the rules of the annex section 3, and a run with the network disabled)

### TEST-PLAT-069 — Annex: the adapter loads and docks
- **Verifies:** AC-PLAT-049.1
- **Method:** integration (the engine editor started under the sandbox of the annex section 4, 19 symbol resolutions, an ABI major mismatch, 3 viewport sizes, the 24 steps of `t01` as forwarded input)

### TEST-PLAT-070 — Annex: texture equality per step, goldens and mode 1
- **Verifies:** AC-PLAT-050.1, AC-PLAT-050.2
- **Method:** integration (the automated runner of the annex section 5 over the 46 trace steps with a texture read-back after each step, the 4 viewport captures, the 12 draw lists and 6 frames of the adapter against the goldens, the 24-step mode 1 parity)

### TEST-PLAT-071 — Annex: persistence by reopening
- **Verifies:** AC-PLAT-051.1
- **Method:** integration (5 cycles of save, close the engine editor, start it, compare the texture and capture the sprite)

### TEST-PLAT-072 — Annex: screenshots at named points
- **Verifies:** AC-PLAT-052.1
- **Method:** integration (one run; the 8 files, their sizes, the non-blank check and the report)
