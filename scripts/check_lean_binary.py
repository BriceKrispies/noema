"""Exercise pinned binary arithmetic on the fresh proof-ingest fixture."""
from copy import deepcopy
from importlib.util import module_from_spec, spec_from_file_location
from pathlib import Path
from unittest.mock import patch


def retrieve_binary(project, commit, root, sources, db):
    """Finish the native RPC before the caller opens its read transaction."""
    spec = spec_from_file_location("translations", Path(__file__).with_name("prove-lean-translations.py"))
    tr = module_from_spec(spec)
    spec.loader.exec_module(tr)
    path = "Fixture/Composed.lean"
    tasks = [dict(id=name.lower(), name=name, module="Fixture.Composed", path=path,
                  sha256=tr.digest(sources[path]), domain=["Nat", "Nat"], result="Nat",
                  spec=description, inputs=[[9, 4], [0, 0]])
             for name, description in (("cut", "Truncated difference"), ("addBoth", "Sum"))]
    # Git pins belong to the temporary project. The verifier executable
    # still comes from the checkout that built the fixture's host.
    with patch.object(tr.base, "REPO", project):
        batch = tr.base.validate(dict(commit=commit, root=root, tasks=tasks))
    assert tr.linked_batch(batch, True)
    calls = {}
    records, revision = tr.retrieve(batch, db, calls)
    assert revision == 2 and calls.keys() == {"cut", "addboth"}
    for ident, result in (("cut", 5), ("addboth", 13)):
        assert calls[ident]["binding"]["inputs"] == [{"int": 9}, {"int": 4}]
        assert calls[ident]["result"] == result

    def check(ids, get):
        canonical = tr.authenticate_records(batch, records, calls, ids, get)
        assert len(canonical) == 2
        for task in batch["tasks"]:
            key = tr.base.eval_prefix(task) + task["name"]
            call = calls[task["id"]]
            assert call["binding"]["entry"] == key
            assert call["content"][key] == tr.digest(canonical[key]) == ids[key]
            assert call["binding"]["table"] in call["content"]
        # Render from the actual RPC readback and authenticated bytes.
        # The translation suite checks the generated Lean on fresh names.
        _, names = tr.render_linked(batch, records, canonical)
        for task in batch["tasks"]:
            for theorem in ("binaryHead", "prepared", "boundForAll"):
                assert "Expected_" + task["id"] + "." + theorem in names

        # Both tables and entries are genuine members of the same step
        # with identical carriers. Only the selected declaration owns them.
        cut, add = (calls[i]["binding"] for i in ("cut", "addboth"))
        assert cut["step"] == add["step"] and cut["proof"] == add["proof"]
        for field, reason in (("table", "different or reused natural agreement table"),
                              ("entry", "wrong application entry")):
            assert cut[field] != add[field]
            changed = deepcopy(calls)
            changed["cut"]["binding"][field] = add[field]
            try:
                tr.authenticate_records(batch, records, changed, ids, get)
            except ValueError as exc:
                assert reason in str(exc), exc
            else:
                raise AssertionError("accepted a sibling binary " + field)

    return check
