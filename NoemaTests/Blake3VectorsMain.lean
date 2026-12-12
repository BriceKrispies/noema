import NoemaTests.Blake3Vectors
/-!
# `noema-blake3-vectors` (WG-6753)

The complete run of the official BLAKE3 test vectors against the evaluator: every input length of
`NoemaTests/fixtures/blake3/test_vectors.json` in all three modes (hash, keyed hash, derive key), the whole extended
output. A heavy check (minutes), not part of the routine tests: `noema-lang-test` runs a fast subset of the same
vectors. `--lengths 1,64,1025` runs only those input lengths and `--time` prints the time of each.
-/
def main (args : List String) : IO UInt32 := do
  let lens := match args.dropWhile (· != "--lengths") with
    | _ :: x :: _ => (x.splitOn ",").filterMap String.toNat?
    | _ => []
  let log ← IO.mkRef #[]
  let n ← NoemaTests.Blake3Vectors.run log "NoemaTests/fixtures/blake3/test_vectors.json" lens (args.contains "--time")
  let fails ← log.get
  if fails.isEmpty then
    IO.println s!"noema-blake3-vectors: all passed ({n} official vector checks)"
    return 0
  for f in fails do IO.eprintln f
  return 1
