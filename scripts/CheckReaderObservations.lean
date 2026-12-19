import Noema.Ingest.ReaderObservations

/- Run with lake env lean -DwarningAsError=true scripts/CheckReaderObservations.lean. -/
open Noema.Ingest Noema.Ingest.ReaderObservations

namespace ReaderControls

private def a : FileIn := ⟨"src/a", "100644", "first", [65]⟩
private def b : FileIn := ⟨"src/b", "100755", "second", [66]⟩
private def link : FileIn := ⟨"src/link", "120000", "target", [97]⟩
private def elsewhere : FileIn := ⟨"lib/c", "100644", "extra", [67]⟩
private def origin : Tree := ⟨[a, b, link], by decide⟩
private def other : Tree := ⟨[a, b, elsewhere], by decide⟩

-- The first returned path controls both reads. A symlink is invisible
-- to the regular-file lookup and walk, just like an absent input.
private def readFirst : Reader (List UInt8) :=
  .list "src/" fun names =>
    match names[0]? with
    | none => .done (.error "empty directory")
    | some path => .bytes "src/link" fun
      | .ok _ => .done (.error "unexpected regular file")
      | .error _ => .bytes path fun
        | .error why => .done (.error why)
        | .ok first => .bytes path fun
          | .error why => .done (.error why)
          | .ok second => .done (.ok (first.toList ++ second.toList))

private def listing : Observation := .walk "src/" [("src/a", "100644"), ("src/b", "100755")]
private def miss : Observation := .blob "src/link" none
private def hit : Observation := .blob "src/a" (some ⟨"100644", "first", [65]⟩)
private def observed : Trace := [listing, miss, hit, hit]
private def stored : List Read :=
  [.walk "src/" "**" (walkDigest origin.entries "src/" "**"), .blob "src/link" "" "",
   .blob "src/a" "100644" "first", .blob "src/a" "100644" "first"]

#guard (check other readFirst stored observed).bind Except.toOption == some [65, 65]
example : run other readFirst = run origin readFirst :=
  run_eq_of_agree (by decide +kernel)

-- Reject truncated, extended, permuted and misdirected traces even when
-- every individual observation still holds and the receipts match them.
private def refused (obs : Trace) :=
  (check other readFirst (obs.map Observation.read) obs).isNone
#guard refused [listing, miss, hit]
#guard refused (observed ++ [hit])
#guard refused [listing, hit, miss, hit]
#guard refused [listing, .blob "another-miss" none, hit, hit]
#guard (check other readFirst stored.tail observed).isNone
#guard (check other readFirst stored.reverse observed).isNone

private def stale (t : Tree) := (check t readFirst stored observed).isNone
-- A byte mismatch with the same claimed ID cannot pass. Walking compares
-- order even when the sorted walk digest is unchanged.
#guard stale ⟨[{a with bytes := [88]}, b], by decide⟩
#guard stale ⟨[{a with gitBlob := "changed"}, b], by decide⟩
#guard stale ⟨[{a with mode := "100755"}, b], by decide⟩
#guard stale ⟨[a, {b with mode := "100644"}], by decide⟩
#guard stale ⟨[b, a], by decide⟩
#guard stale ⟨[a, b, {link with mode := "100644"}], by decide⟩
#guard stale ⟨[a], by decide⟩

-- A valid deterministic refusal is distinct from rejected evidence.
private def needFile : Reader ByteArray := .bytes "src/link" .done
#guard match check origin needFile [.blob "src/link" "" ""] [miss] with
  | some (.error reason) => reason == "missing input src/link"
  | _ => false
#guard (check origin needFile [] []).isNone

-- Invalid UTF-8 still records a blob, even when the digest result is absent.
private def badText : Tree := ⟨[{a with bytes := [255]}], by decide⟩
private def digest : Reader (Option String) := .textDigest "src/a" fun d => .done (.ok d)
#guard match run badText digest with
  | (.ok none, [.blob "src/a" (some _)]) => true
  | _ => false

#print axioms Noema.Ingest.ReaderObservations.walk_read
#print axioms Noema.Ingest.ReaderObservations.replay_run
#print axioms Noema.Ingest.ReaderObservations.replay_sound
#print axioms Noema.Ingest.ReaderObservations.run_eq_of_agree
#print axioms Noema.Ingest.ReaderObservations.check_sound
#print axioms Noema.Ingest.ReaderObservations.check_run

end ReaderControls
