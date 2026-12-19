"""Signed extensions of pinned natural arithmetic for linked replay (WG-7228).

The wire only suggests an expression and a machine derivation. Lean checks
the expression independently against the original extracted IR, and checks
the derivation against the decoded definitions in the live snapshot.
"""
import json
import re

from linked_obligations import guarded_nat


_NAME = re.compile(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*")
_S = "SignedApplication"


def _body(record):
    """Only pure unary and binary monomorphic integer arrows."""
    decl = record["defn"]
    node, ty = decl["body"], decl["ty"]
    if type(decl["params"]) is not int or decl["params"] != 0:
        raise ValueError("polymorphic signed application")
    arity = 0
    while type(node) is dict and set(node) == {"fn"}:
        fn = node["fn"]
        if (arity == 2 or fn["dom"] != "int" or fn["eff"] != []
                or ty != {"arrow": ["int", [], fn["cod"]]}):
            raise ValueError("invalid signed application arrow")
        arity += 1
        ty, node = fn["cod"], fn["body"]
    if not arity or ty != "int":
        raise ValueError("expected a signed unary or binary integer function")
    return arity, node


def _step(expr, env, resolve):
    if type(expr) is not dict or len(expr) != 1:
        raise ValueError("malformed signed arithmetic")
    tag, data = next(iter(expr.items()))
    if tag == "var":
        if type(data) is not int or not 0 <= data < len(env) or env[data] is None:
            raise ValueError("invalid signed variable slot")
        return env[data], "(ev_var rfl)"
    if tag == "lit":
        if (type(data) is dict and set(data) == {"int"}
                and type(data["int"]) is int and 0 <= data["int"] < 2**256):
            return str(data["int"]), "ev_lit"
    if tag == "app":
        head, args = expr, []
        while type(head) is dict and set(head) == {"app"}:
            head, arg = head["app"]
            args.append(arg)
        if type(head) is not dict or set(head) != {"ref"} or head["ref"][1] != []:
            raise ValueError("expected a direct signed application")
        i, arity = resolve(head["ref"][0])
        if len(args) != arity:
            raise ValueError("unsaturated signed application")
        terms = [_step(arg, env, resolve) for arg in reversed(args)]
        xs = " ".join(term for term, _ in terms)
        proofs = " ".join(proof for _, proof in terms)
        return f"(signedFn{i} {xs})", f"(sc{i}.app {xs} {proofs})"
    if tag == "let":
        guarded = guarded_nat(expr)
        if guarded is None:
            value, rest = data
            v, hv = _step(value, env, resolve)
            result, hr = _step(rest, [v, *env], resolve)
            return result, f"(ev_let (x := {_S}.encode {v}) {hv} {hr})"
        op, left, right = guarded
        x, hx = _step(left, env, resolve)
        y, hy = _step(right, [x, *env], resolve)
        if op == "sub":
            value, lemma = f"({_S}.sub {x} {y})", f"{_S}.ev_sub"
        else:
            symbol = {"div": "/", "mod": "%"}[op]
            value, lemma = f"({x} {symbol} {y})", "ev_int_" + op
        return value, f"({lemma} (x := {x}) (y := {y}) {hx} {hy})"
    if tag == "prim" and data[0] in ("int.add", "int.mul"):
        op, (left, right) = data
        x, hx = _step(left, env, resolve)
        y, hy = _step(right, env, resolve)
        symbol = "+" if op == "int.add" else "*"
        return (f"({x} {symbol} {y})",
                f"({_S}.ev_{op[4:]} (x := {x}) (y := {y}) {hx} {hy})")
    raise ValueError("unsupported signed arithmetic operation")


def emit(name, prefix, keys, records, pinned, args):
    """Extend the independent Expected namespace using its own verified pin binders."""
    if (not keys or keys[0] != prefix + name or len(set(keys)) != len(keys)
            or not re.fullmatch(r"lean\.eval\.[0-9a-f]{64}\.", prefix)
            or any(not k.startswith(prefix) or not _NAME.fullmatch(k[len(prefix):]) for k in keys)):
        raise ValueError("invalid signed closure")
    indices = {k: i for i, k in enumerate(keys)}
    done, pending = {}, set()
    defs, steps, labels = [], [], []

    def visit(key):
        if key not in indices or key in pending:
            raise ValueError("unknown or recursive signed helper")
        if key in done:
            return done[key]
        i = indices[key]
        arity, expr = _body(records[key])
        pending.add(key)
        params = ["x", "y"][:arity]
        env = [v for x in reversed(params) for v in (x, None)]
        term, proof = _step(expr, env, visit)
        pending.remove(key)
        xs = " ".join(params)
        kind = "UnaryCall" if arity == 1 else "BinaryCall"
        enc = "SignedApplication.encode " * (arity + 1)
        defs.append(f"""
def signedFn{i} ({xs} : Int) : Int := {term}
theorem signedIR{i} ({xs} : Int) :
    SignedApplication.eval extracted {len(keys)} {json.dumps(key[len(prefix):])} [{', '.join(params)}] =
      some (signedFn{i} {xs}) := rfl""")
        steps.append(f"""  have found{i} : live.toProgram.def? key{i} = some decl{i} :=
    SignedApplication.resolve bytes{i} h{i}
  have sc{i} : {kind} live.toProgram key{i} {enc}signedFn{i} := by
    refine {kind}.of_body found{i} rfl ?_
    intro {xs}
    unfold signedFn{i}
    exact {proof}""")
        labels.append(f"signedIR{i}")
        done[key] = i, arity
        return i, arity

    _, arity = visit(keys[0])
    if len(done) != len(keys):
        raise ValueError("unreachable signed helper")
    kind, rule = ("UnaryCall", "unary") if arity == 1 else ("BinaryCall", "binary")
    enc = "SignedApplication.encode " * (arity + 1)
    params = ["x", "y"][:arity]
    xs = " ".join(params)
    image = " ".join(f"(Int.ofNat {x})" for x in params)
    defs.append(f"""
theorem signedMachine (live : Snapshot) {pinned} :
    {kind} live.toProgram key0 {enc}signedFn0 := by""")
    defs.extend(steps)
    defs.append(f"""  exact sc0
theorem signedAgreement (live : Snapshot) {pinned} (origin : SourceDecl) :
    LiveLink.checkLowering {json.dumps(prefix[:-1])} extracted slice live key0 = true ∧
    (∀ {xs} : Int, SignedApplication.eval extracted {len(keys)} {json.dumps(name)} [{', '.join(params)}] =
      some (signedFn0 {xs})) ∧
    FormalCoverage.AllInputs live key0 origin (SignedApplication.{rule}Spec signedFn0 decl0) ∧
    ∀ {xs} : Nat, signedFn0 {image} = Int.ofNat (_root_.{name} {xs}) :=
  ⟨(authenticated live {args}).2, signedIR0,
    SignedApplication.{rule} (g := _root_.{name}) rfl rfl (signedMachine live {args})
      (.of_run fun {xs} => (execution live {args} {xs}).1)⟩""")
    return "\n".join(defs), [*labels, "signedMachine", "signedAgreement"]
