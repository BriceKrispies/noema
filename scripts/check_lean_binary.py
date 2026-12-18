"""Exercise pinned binary arithmetic on the fresh proof-ingest fixture."""
from copy import deepcopy
from importlib.util import module_from_spec, spec_from_file_location
import os
from pathlib import Path
from unittest.mock import patch


def retrieve_binary(project, commit, root, sources, db):
    """Finish the native RPC before the caller opens its read transaction."""
    spec = spec_from_file_location("translations", Path(__file__).with_name("prove-lean-translations.py"))
    tr = module_from_spec(spec)
    spec.loader.exec_module(tr)
    project = project.resolve(strict=True)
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
        source, names = tr.render_verification(batch, records, True, canonical, calls)
        for task in batch["tasks"]:
            for theorem in ("binaryHead", "prepared", "boundForAll"):
                assert "Expected_" + task["id"] + "." + theorem in names
            assert "catalogCall_" + task["id"] in names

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

        # Use the fresh fixture's own module and the stack's verifier imports.
        # This regression does not issue a clean-build verification report.
        lib = project / ".lake/build/lib/lean"
        module = lib / Path(path).with_suffix(".olean")
        assert (project / path).read_bytes() == sources[path]
        assert module.is_file() and module.resolve() == module
        tr.base.check_origin(module, project / path)
        imports = os.pathsep.join(map(str, (lib, tr.base.REPO / ".lake/build/lib/lean")))
        env = dict(os.environ, LEAN_PATH=imports)
        rows = tr.base.run(project, "lean", "-t0", "-DwarningAsError=true", "--stdin",
                           env=env, data=source)
        tr.audit(rows.decode().splitlines(), names)

    return check
