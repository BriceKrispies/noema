"""Dictionary projections in the shared check-proof-ingest fixture."""
from hashlib import sha256


CUSTOM = """structure ObservationInput where
  mark : Bool
  count : Nat
def readMark (a _b : ObservationInput) : Bool := a.mark
abbrev chosen : BEq ObservationInput := @BEq.mk ObservationInput readMark
def chosen.beq (_a _b : ObservationInput) : Bool := false
abbrev indirectObservation : BEq ObservationInput := chosen
"""


def request(root, name="instBEqDerivedSample", module="DerivedRecord"):
    return dict(root=root, path=f"Fixture/{module}.lean", name=name, observation="BEq.beq")


def record(tid, mark, count):
    return {"con": {"type": tid, "ctor": 0, "args": [{"bool": mark}, {"int": count}]}}


def check_beq_observations(declarations, root, source):
    params = request(root)
    result = declarations(params)["result"]
    assert not result["checkedDefinitions"], result
    body, = result["kernelBodies"]
    dictionary, = body["definitions"]
    assert dictionary["derivedOperation"] and not dictionary["executableAgreement"], dictionary
    view, = result["checkedObservations"]
    prefix = "lean.eval." + sha256(source.encode()).hexdigest() + "."
    tid = prefix + "DerivedSample"
    assert view["carrier"] == "DerivedSample" and view["name"] == params["name"], view
    assert view["observation"] == "BEq.beq" and view["method"] == params["name"] + ".beq", view
    assert view["id"] == prefix + view["method"] and view["returns"] == "bool", view
    assert view["domains"] == [{"adt": [tid, []]}] * 2, view
    assert view["agreement"] == "structuralKernelDefEq" and "invocation" not in view, view
    sample = record(tid, True, 0)
    for other, expected in [(sample, True), (record(tid, False, 0), False), (record(tid, True, 9), False)]:
        args = [sample, other]
        data = declarations(dict(params, arguments=args))["result"]
        row, = data["checkedObservations"]
        assert row["invocation"] == {"args": args, "result": {"bool": expected}}, row
        assert not data["checkedDefinitions"], data

    # A same-name decoy is executable. The constructor chooses a different
    # method that reads just the left flag, even when both records differ.
    custom = request(root, "chosen", "Dictionary")
    name = "lean.eval." + sha256(CUSTOM.encode()).hexdigest() + ".ObservationInput"
    pair = [record(name, True, 0), record(name, False, 7)]
    actual, = declarations(dict(custom, arguments=pair))["result"]["checkedObservations"]
    assert actual["method"] == "readMark" and actual["invocation"]["result"] == {"bool": True}, actual
    direct = dict(root=root, path=custom["path"], name="chosen.beq", arguments=pair)
    decoy, = declarations(direct)["result"]["checkedDefinitions"]
    assert decoy["invocation"]["result"] == {"bool": False}, decoy
    assert "error" in declarations(dict(custom, name="indirectObservation"))
    assert "error" in declarations(dict(custom, name="chosen.beq"))
    for extra in [dict(observation=None), dict(observation="BEq"), dict(observation="Inhabited.default"),
                  dict(path=custom["path"]), dict(module="Fixture.Dictionary"), dict(name=view["method"]),
                  dict(name="instInhabitedDerivedSample"), dict(typeArguments=[], arguments=[sample, sample]),
                  dict(arguments=[]), dict(arguments=[sample]), dict(arguments=[sample] * 3),
                  dict(arguments=[sample, pair[0]]), dict(arguments=[record(tid, True, -1), sample])]:
        reply = declarations({**params, **extra})
        assert "error" in reply, reply
    for key in ["name", "path", "observation"]:
        bad = dict(params, arguments=[sample, sample])
        del bad[key]
        assert "error" in declarations(bad), bad


def check_beq_invalidation(declarations, root, rpc):
    # Overwrite the selected method with a well-typed, different method
    # for the very same carrier. Both access paths must reject the change.
    params = request(root, "chosen", "Dictionary")
    checked = declarations(dict(root=root, path=params["path"]))["result"]["checkedDefinitions"]
    ids = {row["name"]: row["id"] for row in checked}
    key = ids["readMark"]
    decoy = rpc("object.get", id=ids["chosen.beq"])["object"]
    assert rpc("txn.commit", authorizedChanges=[key], ops=[{"put": [key, decoy]}])["committed"]
    assert "error" in declarations(params)
    assert "error" in declarations(dict(root=root, path=params["path"], name="readMark"))
