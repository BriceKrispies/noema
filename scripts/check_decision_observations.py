"""Decision-bit calls in the shared check-proof-ingest fixture."""
from hashlib import sha256


DECISIONS = """namespace DecisionFixture
structure Item where
  left : String
  right : String
  count : Nat
  delta : Int
  flag : Bool
  byte : UInt8
  deriving DecidableEq, BEq
def aliasDecision : DecidableEq Item := instDecidableEqItem.decEq
local instance (priority := high) changed : DecidableEq Nat := fun x y => Nat.decEq x y
structure Changed where
  number : Nat
  deriving DecidableEq
end DecisionFixture
"""

PREFIX = "lean.eval." + sha256(DECISIONS.encode()).hexdigest() + "."
RECORD = "DecisionFixture.Item"
INSTANCE = "DecisionFixture.instDecidableEqItem"
METHOD = INSTANCE + ".decEq"
ENTRY = PREFIX + METHOD + "._decision"


def request(root):
    return dict(root=root, path="Fixture/Decisions.lean", name=INSTANCE, observation="Decidable.decide")


def record(left="α", right="", count=0, delta=-7, flag=False, byte=255):
    fields = [{"str": left}, {"str": right}, {"int": count}, {"int": delta},
              {"bool": flag}, {"u8": byte}]
    return {"con": {"type": PREFIX + RECORD, "ctor": 0, "args": fields}}


def check_decision_observations(declarations, root):
    params = request(root)
    result = declarations(params)["result"]
    row, = result["checkedObservations"]
    assert not result["checkedDefinitions"] and "invocation" not in row, result
    assert row["name"] == INSTANCE and row["method"] == METHOD and row["carrier"] == RECORD, row
    assert row["observation"] == params["observation"] and row["agreement"] == "derivedDecision", row
    assert row["domains"] == [{"adt": [PREFIX + RECORD, []]}] * 2 and row["returns"] == "bool", row
    assert row["id"] == ENTRY, row
    base = dict(root=root, path=params["path"])
    module = declarations(dict(base, module="Fixture.Decisions"))["result"]
    body, = module["kernelBodies"]
    roles = {d["name"]: d for d in body["definitions"]}
    for name in [INSTANCE, METHOD]:
        assert roles[name]["derivedOperation"] and not roles[name]["executableAgreement"], roles[name]
    assert not {INSTANCE, METHOD, METHOD + "._decision"}.intersection(
        r["name"] for r in module["checkedDefinitions"]), module
    sample = record()
    for other, expected in [(sample, True), (record(left=""), False), (record(right="α"), False),
                            (record(count=2**90), False), (record(delta=7), False),
                            (record(flag=True), False), (record(byte=0), False)]:
        args = [sample, other]
        observed, = declarations(dict(params, arguments=args))["result"]["checkedObservations"]
        assert observed["invocation"] == {"args": args, "result": {"bool": expected}}, observed
    # A direct alias has exactly the same method and dependent type. A
    # local Nat instance has the same answers. Neither was regenerated.
    for name in ["DecisionFixture.aliasDecision", "DecisionFixture.instDecidableEqChanged",
                 METHOD, METHOD + "._decision", "DecisionFixture.instBEqItem"]:
        assert "error" in declarations(dict(params, name=name)), name
    for name in [INSTANCE, METHOD, METHOD + "._decision"]:
        assert "error" in declarations(dict(base, name=name, arguments=[sample, sample])), name
    foreign = record()
    foreign["con"]["type"] = "Other.Item"
    for args in [[], [sample], [sample] * 3, [sample, foreign], [sample, {"bool": True}],
                 [sample, record(left="different", count=-1)], [sample, record(byte=256)]]:
        assert "error" in declarations(dict(params, arguments=args)), args
    for extra in [dict(observation="BEq.beq"), dict(observation="DecidableEq"),
                  dict(module="Fixture.Dictionary"), dict(typeArguments=[])]:
        assert "error" in declarations({**params, **extra}), extra


def check_decision_invalidation(declarations, root, rpc):
    # Keep the exact executable signature and replace the body with true.
    obj = rpc("object.get", id=ENTRY)["object"]
    obj["defn"]["body"]["fn"]["body"]["fn"]["body"] = {"lit": {"bool": True}}
    assert rpc("txn.commit", authorizedChanges=[ENTRY], ops=[{"put": [ENTRY, obj]}])["committed"]
    assert "error" in declarations(request(root))
