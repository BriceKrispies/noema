# Quarry: a stress corpus for Noema ingestion

A small but complete full-stack application, a makerspace equipment-booking system, written to be ingested
by Noema (WG-6531, under WG-6247). It runs, and it is deliberately full of the things that make ingestion
hard: several languages calling each other, frameworks and third-party libraries, code generated across
language boundaries, names that only resolve at runtime, bad practices, and byte-level traps.

- `CONTRACT.md`: what every part agrees on (database, fee rule, C ABI, wasm exports, HTTP endpoints).
- `scenarios/`: one JSON file per hard case, naming its files and why it is hard. This is the index an
  ingestion test reads.
- `scripts/`: build everything offline, create a fresh database, run the smoke check.

Everything here builds offline from the toolchains and package caches listed in `CONTRACT.md`.
Git keeps every byte as written (`.gitattributes`): do not let an editor or formatter normalise files.
Some code here is wrong on purpose; a scenario file says so where it is.
