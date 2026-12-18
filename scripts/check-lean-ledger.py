"""WG-7208 controls using the existing bootstrap build and its actual transaction."""
from copy import deepcopy
import json
import os
from pathlib import Path


def check_handoff(args, result, live_rpc, verifier):
    # Separate the simulated origin from both the real fixture and the copy
    # that passed the first replay. Reject only after taking that copy.
    draft = result["draft"]
    submitted = json.loads(args.staged.read_bytes())
    exe = args.noema.resolve()
    with verifier["verification_directory"]() as tmp:
        source, snapshot = tmp / "origin.db", tmp / "first.db"
        verifier["copy_db"](args.db, source)
        identity = source.stat()
        verifier["copy_db"](source, snapshot)
        with verifier["checker"](exe, snapshot, None) as call:
            initial = verifier["read_staged"](call, draft, submitted)

        def observe(path):
            return verifier["check_handoff"](path, identity, exe, None, tmp, draft, submitted, initial)

        expected = dict(base=initial["parent"]["rev"], snapshot=initial["parent"]["snapshot"],
                        **draft, state="pending", promotionAuthorized=False)
        assert observe(source) == expected == result["sourceAtHandoff"]
        with live_rpc(source) as call:
            heads = call("branch.list", {})["result"]
            assert call("proposal.reject", {"proposal": draft["proposal"]})["result"]["rejected"]
            assert call("branch.list", {})["result"] == heads
            assert call("rev.get", {})["result"] == initial["parent"]
            assert call("rev.get", {"rev": draft["rev"]})["result"] == initial["revision"]
        with verifier["checker"](exe, snapshot, None) as call:
            assert verifier["read_staged"](call, draft, submitted) == initial
        for path, reason in ((source, "stale or inactive draft"), (snapshot, "source database replaced")):
            try:
                observe(path)
            except ValueError as error:
                assert reason in str(error), error
            else:
                raise AssertionError(f"accepted stale source at handoff: {path}")


def check(args, result, live_rpc, verifier, puts):
    check_handoff(args, result, live_rpc, verifier)
    db, led, relation = args.ledger_db, result["ledger"], result["relation"]
    assert Path(result["ledgerDb"]) == db.resolve() and not db.samefile(args.db)
    assert led["state"] == "pending" and led["promotionAuthorized"] is False
    if os.name != "nt":
        assert db.stat().st_mode & 0o077 == 0
    pins = dict(result["draft"], after=relation["after"])
    request = dict(pins, ledgerRev=led["rev"])
    replay = "lean.replayInvalidation"
    with live_rpc(db) as read:
        head = read("rev.get", {})["result"]
        old, = head["parents"]
        assert head["rev"] == led["base"]
        assert read(replay, request)["result"] == dict(ledger=led, relation=relation)
        assert read("rev.get", {"branch": led["branch"]})["result"]["snapshot"] == led["snapshot"]
        assert read("rev.diff", dict(a=head["rev"], b=led["rev"]))["result"] == {
            "added": [led["id"]], "removed": [], "changed": []}
        note = read("object.get", dict(id=led["id"], rev=led["rev"]))["result"]
        assert note["contentId"] == led["content"] and note["deps"] == [relation["after"]]
        assert note["id"] == "lean.invalidation:" + led["content"]
        body = json.loads(note["object"]["note"]["text"])
        assert body["schema"] == "lean.pendingInvalidation.v1" and body["proposal"] == pins["proposal"]
        assert body["relation"] == relation
        for side, rev in (("before", old), ("staged", pins["rev"]), ("after", head["rev"])):
            meta = read("rev.get", {"rev": rev})["result"]
            pin = body[side] if side == "staged" else body[side]["revision"]
            assert pin == dict(rev=rev, snapshot=meta["snapshot"])
            if side == "staged":
                continue
            evidence = body[side]
            assert evidence["root"]["id"] == relation[side]
            entries = [r[side] for r in relation["invalidation"]["obligations"] if r[side]["storedProgram"]]
            apps = evidence["applications"]
            assert len(entries) == len(apps) > 0
            for declaration, app in zip(entries, apps):
                assert app["name"] == declaration["name"] and app["module"] == declaration["module"]
                assert app["entry"]["id"] == declaration["storedProgram"]["id"]
                assert app["proof"]["id"] == declaration["checkedMember"]
                assert app["table"]["id"].startswith("lean.calls:")
                for obj in [evidence["root"], app["step"], app["proof"], app["entry"], app["table"]]:
                    assert read("object.get", dict(id=obj["id"], rev=rev))["result"]["contentId"] == obj["content"]
        for changed in ({"ledgerRev": old}, {"rev": old}, {"after": relation["before"]},
                        {"promotionAuthorized": True}):
            assert "error" in read(replay, request | changed)
        assert "error" in read("lean.prepareInvalidation", pins)
        assert read("rev.get", {})["result"] == head

    # Build the identical candidate through the API, then commit one false
    # note on the right branch at the right parent and under the expected id.
    # A second commit editing an existing note would only test ancestry.
    candidate = db.with_name("ledger-candidate.db")
    verifier["copy_db"](args.db, candidate)
    with live_rpc(candidate) as call:
        tx = dict(base=old, authorizedChanges=relation["snapshotImpact"]["diff"]["changed"],
                  ops=[{"put": [key, obj]} for key, obj in puts.items()])
        rebuilt = call("txn.commit", tx)["result"]["revision"]
        assert rebuilt["rev"] == head["rev"] and rebuilt["snapshot"] == head["snapshot"]
        txn = call("lean.prepareInvalidation", pins)["result"]
        assert txn["ops"] == [{"put": [led["id"], note["object"]]}]
        assert txn["branch"] == led["branch"] and txn["base"] == head["rev"]
        assert "result" in call("branch.create", dict(name=txn["branch"], rev=txn["base"]))
    for fault in ("proof", "caller", "effects", "application", "authority"):
        store = db.with_name("ledger-" + fault + ".db")
        verifier["copy_db"](candidate, store)
        false = deepcopy(body)
        rows = false["relation"]["invalidation"]["obligations"]
        if fault in ("proof", "caller"):
            rows.remove(next(r for r in rows if r["reason"] == fault))
        elif fault == "effects":
            # Preserve both entry keys and every declared caller. A missing
            # effect field cannot be inferred from an old, empty effect list.
            caller = next(r for r in rows if r["before"]["name"] == "callerOfInc")
            assert caller["before"]["storedProgram"]["entryEffects"] == []
            assert caller["after"]["storedProgram"].pop("entryEffects") == []
        elif fault == "application":
            def target(side):
                return next(r for r in false[side]["applications"] if r["name"] == result["name"])
            assert target("after")["table"] != target("before")["table"]
            target("after")["table"] = target("before")["table"]
        else:
            false["relation"]["promotionAuthorized"] = True
        forged = deepcopy(txn)
        forged["ops"][0]["put"][1]["note"]["text"] = json.dumps(false, ensure_ascii=False, separators=(",", ":"))
        with live_rpc(store) as call:
            assert call("txn.commit", forged)["result"]["rev"] == led["rev"]
            assert call(replay, request)["error"]["message"] == "pending ledger differs from replay"
            assert call("rev.get", {})["result"] == rebuilt

    # Existing files, including an alias of the input, cannot be replaced.
    alias = db.with_name("alias.db")
    alias.hardlink_to(args.db)
    for existing in (db, args.db, alias):
        try:
            verifier["ledger_path"](existing, args.repo.resolve(), args.db, db.parent / "unused")
        except ValueError:
            continue
        raise AssertionError("accepted existing database output")
    rejected = db.with_name("ledger-rejected.db")
    verifier["copy_db"](db, rejected)
    with live_rpc(rejected) as call:
        assert "result" in call("proposal.reject", {"proposal": pins["proposal"]})
        assert "inactive draft" in call(replay, request)["error"]["message"]
