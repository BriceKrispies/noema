"""Independent Lean obligations for linked translation certificates (WG-7157).

The verifier calls emit with its original batch, object readback and authenticated
bytes, before asking proof search for any evidence. Only the *terms* on the
right of := in replay refer to the proof namespace. No proposed statement,
dependency list, theorem inventory or example enters the expected propositions.
As with the rest of the verifier, only trusted templates may emit Lean commands.
"""
import json
import re
from hashlib import sha256


_NAME = re.compile(r"[A-Za-z][A-Za-z0-9_']*(\.[A-Za-z][A-Za-z0-9_']*)*")
_TYPES = {("Nat", "Nat"), ("Int", "Nat"), ("List Nat", "Nat"), ("List UInt8", "Nat"),
          ("List Nat", "List Nat")}


def _symbol(s):
    if type(s) is not str or not re.fullmatch(r"[a-zA-Z0-9_.'-]*", s):
        raise ValueError("invalid linked object symbol")
    return json.dumps(s)


def _wire(v):
    # Reconstruct Json.J independently of the proof searcher's quotation.
    if type(v) is dict:
        fields = (f"({_symbol(k)}, {_wire(x)})" for k, x in v.items())
        return ".obj [" + ", ".join(fields) + "]"
    if type(v) is list:
        return ".arr [" + ", ".join(map(_wire, v)) + "]"
    if type(v) is str:
        return ".str " + _symbol(v)
    if type(v) is int and 0 <= v < 2 ** 256:
        return ".num " + str(v)
    if type(v) is bool:
        return ".bool " + json.dumps(v)
    raise ValueError("invalid linked object data")


def _refs(v):
    if type(v) is dict:
        if "ref" in v:
            yield v["ref"][0]
        for x in v.values():
            yield from _refs(x)
    elif type(v) is list:
        for x in v:
            yield from _refs(x)


def _applications(expr, path=()):
    """Read complete curried applications directly from the stored wire tree.

    Each operand retains its own wire expression and route. Visit nested calls
    in argument order after the head, counting nullary references as well.
    """
    if type(expr) is not dict or len(expr) != 1:
        raise ValueError("invalid scalar expression")
    tag, value = next(iter(expr.items()))
    if tag in ("lit", "var"):
        return
    if tag in ("ref", "app"):
        head, route, args = expr, path, []
        while "app" in head:
            head, arg = head["app"]
            args.append((route + (1,), arg))
            route += (0,)
        if set(head) != {"ref"} or head["ref"][1] != []:
            raise ValueError("expected direct monomorphic scalar reference")
        args.reverse()
        yield path, head["ref"][0], args
        for route, arg in args:
            yield from _applications(arg, route)
        return
    if tag == "fn":
        yield from _applications(value["body"], path + (2,))
    elif tag in ("let", "if"):
        for i, child in enumerate(value, 3 if tag == "let" else 5):
            yield from _applications(child, path + (i,))
    elif tag == "prim":
        for i, child in enumerate(value[1]):
            yield from _applications(child, path + (8, i))
    else:
        raise ValueError("unsupported scalar operand shape")


def operand_evidence(prefix, keys, records, *, live_pins=None, compiler_root=None):
    """Join IR routes to a separate projection of the authenticated readback.

    The expected call sites come from the IR. No operand value, de Bruijn
    index or kernel path comes from the lowering being checked. The optional
    compiler check reads operands directly from the original application spines.
    """
    entries = []
    for key in keys:
        if not key.startswith(prefix):
            raise ValueError("foreign scalar declaration")
        apps = []
        for path, target, args in _applications(records[key]["defn"]["body"]):
            if target not in keys:
                raise ValueError("unbound scalar application")
            operands = ", ".join(f"({list(route)}, {_wire(arg)})" for route, arg in args)
            apps.append(f"({list(path)}, {_symbol(target)}, [{operands}])")
        entries.append(f"({_symbol(key[len(prefix):])}, [{', '.join(apps)}])")
    pre = _symbol(prefix[:-1])
    if live_pins is None:
        binders, snap, live = "", "(Snapshot.ofList objects)", "(Snapshot.ofList objects)"
        setup, transport = "", "(fun _ _ h => h)"
    else:
        pinned, pins = live_pins
        binders, snap, live = f" (live : Snapshot) {pinned}", "slice", "live"
        setup = f"  have pins : LiveBytes.Pins live objects := {pins}\n"
        transport = "(fun _ _ h => LiveBytes.Pins.lookup (slice := slice) pins h)"
    replay = f"""
-- orderedArguments relates extracted IR to the independently decoded body.
def storedOperands : List (String × List (List Nat × String × List (List Nat × Json.J))) :=
  [{', '.join(entries)}]
def readOperands : Option (List (List CallArguments.Application)) := do
  guard (storedOperands.length == extracted.length)
  extracted.mapM fun d => do
    let stored ← storedOperands.lookup d.name
    let sites := CallArguments.calls d
    guard (stored.length == sites.length)
    (sites.zip stored).mapM fun (site, route, target, args) => do
      guard (target == objId {pre} site.callee && args.length == site.args.length)
      let operands ← args.zipIdx.mapM fun ((path, wire), i) => do
        let term ← (Api.decExpr wire).toOption
        pure (CallArguments.Argument.mk (site.route ++ [1, i]) path term)
      pure (CallArguments.Application.mk site.route route operands)
def operandReports := readOperands.getD []
theorem orderedArguments{binders} :
    readOperands = some operandReports ∧ extracted ≠ [] ∧ extracted.length = useRows.length ∧
    CallArguments.Paired (CallArguments.Verified {pre} extracted compilerUses {live})
      (extracted.zip useRows) operandReports := by
{setup}  have ok : CallArguments.replay {pre} extracted compilerUses {snap} useRows operandReports = true := rfl
  exact ⟨rfl, CallArguments.replay_sound {transport} ok⟩"""
    if compiler_root is None:
        return replay
    if not _NAME.fullmatch(compiler_root) or prefix + compiler_root not in keys:
        raise ValueError("invalid compiler operand root")
    return replay + f"""
def compilerOperands : LeanElab.CallOperands.Observations := compiler_operands% _root_.{compiler_root}
theorem compilerArguments{binders} :
    LeanElab.CallOperands.Agrees extracted compilerUses compilerOperands ∧
    extracted ≠ [] ∧ extracted.length = useRows.length ∧
    CallArguments.Paired (CallArguments.Verified {pre} extracted compilerUses {live})
      (extracted.zip useRows) operandReports := by
{setup}  have front : LeanElab.CallOperands.check extracted compilerUses compilerOperands = true := by decide
  have back : CallArguments.replay {pre} extracted compilerUses {snap} useRows operandReports = true := rfl
  exact LeanElab.CallOperands.linked {transport} front back"""


def _require_pure(v, key):
    """Visit nested function types, returned lambdas and callback bodies too."""
    if type(v) is dict:
        if ("perform" in v or "fail" in v or ("arrow" in v and v["arrow"][1])
                or ("fn" in v and v["fn"]["eff"])):
            raise ValueError(f"unsupported effect or failure dependency at {key}")
        for child in v.values():
            _require_pure(child, key)
    elif type(v) is list:
        for child in v:
            _require_pure(child, key)


def _keys(t, prefix, records):
    """Roles in certificate order. Lean checks the entire sorted lowering too."""
    root = prefix + t["name"]
    if t["domain"] in ("Nat", ["Nat", "Nat"]):
        # Determine the target closure from the readback independently of
        # proof search. Keep the entry in slot zero for Finite.prepare_nat.
        reached, pending = set(), [root]
        while pending:
            key = pending.pop()
            if key in reached:
                continue
            if key not in records or not key.startswith(prefix) or not _NAME.fullmatch(key[len(prefix):]):
                raise ValueError("missing or foreign natural helper")
            reached.add(key)
            pending.extend(_refs(records[key]))
        return [root, *sorted(reached - {root})]
    deps = set(_refs(records[root])) - {root}
    if t["domain"] == "Int":
        if len(deps) > 1:
            raise ValueError("unsupported signed helper closure")
        for key in deps:
            if not key.startswith(prefix) or not _NAME.fullmatch(key[len(prefix):]):
                raise ValueError("invalid signed helper identity")
        return [root, *deps]
    helper = [prefix + "List.map"] if t["result"] == "List Nat" else []
    if deps != set(helper):
        raise ValueError("unsupported list helper closure")
    return [root, *helper]


def _signature(name, domain, result):
    # Infer before applying, so a coercible proper subdomain cannot pass.
    return f"(fun {{α : Type}} (_ : α) => α) (@_root_.{name}) = ({domain} → {result})"


def _map_claim():
    # The explicitly ordered frames pin *both* applications of the
    # polymorphic reference, including type arguments and captured values.
    return """∀ (P : Program), P.type? tid = some (listDefinition tid) →
    P.def? key1 = some decl1 → ∀ (n : Nat) (xs : List Nat),
    (∃ v, LogicalRelation.Code.adder.Rel P n v) ∧
    ∀ v, LogicalRelation.Code.adder.Rel P n v →
      let c := Config.eval (.ref key1 [.int, .int]) []
        [.appArg [v] (.var 0), .appArg [listValue tid natValue xs] (.var 0)]
      let y := listValue tid natValue (xs.map (Nat.add n))
      (∃ fuel, (Noema.run P fuel c).1 = .value y) ∧
      ∀ fuel w, (Noema.run P fuel c).1 = .value w → w = y"""


def guarded_nat(expr):
    """Recognize exactly the two temporaries and guard emitted by trPrim.

    Only the left operand is in the surrounding context. The right operand
    lies under the first let. Its temporary may not stand for a source input.
    """
    if type(expr) is not dict or set(expr) != {"let"}:
        return None
    pair = expr["let"]
    if type(pair) is not list or len(pair) != 2:
        return None
    lhs, nested = pair
    if type(nested) is not dict or set(nested) != {"let"}:
        return None
    pair = nested["let"]
    if type(pair) is not list or len(pair) != 2:
        return None
    rhs, branch = pair
    a, b, zero = {"var": 1}, {"var": 0}, {"lit": {"int": 0}}
    le, eq = {"prim": ["int.le", [a, b]]}, {"prim": ["int.eq", [b, zero]]}
    # JSON equality keeps a boolean distinct from a numeric slot or literal.
    actual = json.dumps(branch, sort_keys=True)
    for op, guard, fallback in (("sub", le, zero), ("div", eq, zero), ("mod", eq, a)):
        expected = {"if": [guard, fallback, {"prim": ["int." + op, [a, b]]}]}
        if actual == json.dumps(expected, sort_keys=True):
            return op, lhs, rhs
    return None


def _nat_meaning(expr, depth=0, *, binary=False):
    """Suggest constructors only. Lean fixes the term from the original extraction."""
    if type(expr) is dict and len(expr) == 1:
        slots = (depth, depth + 2) if binary else (depth,)
        if type(expr.get("var")) is int and expr["var"] in slots:
            return "(.var rfl (by decide))"
        lit = expr.get("lit")
        if (type(lit) is dict and set(lit) == {"int"} and
                type(lit["int"]) is int and lit["int"] >= 0):
            return ".natLit"
        prim = expr.get("prim")
        if type(prim) is list and len(prim) == 2:
            op, args = prim
            if op in ("int.add", "int.mul") and type(args) is list and len(args) == 2:
                lhs, rhs = (_nat_meaning(arg, depth, binary=binary) for arg in args)
                return f"(.{op[4:]} {lhs} {rhs})"
        if (guarded := guarded_nat(expr)) is not None:
            op, lhs, rhs = guarded
            left = _nat_meaning(lhs, depth, binary=binary)
            right = _nat_meaning(rhs, depth + 1, binary=binary)
            return f"(.{op} {left} {right})"
    arity = "binary" if binary else "unary"
    raise ValueError(f"{arity} Nat head requires a variable, natural literal or supported arithmetic")


def _unary_meaning(expr, depth=0):
    return _nat_meaning(expr, depth)


def _nat_head(name, pre, pinned, law, *, binary=False):
    """The only live premise is a lookup of the independently pinned bytes."""
    symbol = _symbol(name)
    if binary:
        arity, binders, variables = "binary", "arg arg2", "n m"
        params = "[(arg, .nat), (arg2, .nat)]"
        env = "if z = arg2 then some m else if z = arg then some n else none"
        guard, intro, obtain = 'arg ≠ "$self" ∧ ', "_, _, _, rfl, by decide, ?_", "arg, arg2, body, shape, hu, law"
        carrier, code, fn, extra = "(.arrow .int [] .int)", "(.arrow .nat .nat)", "f", "hu "
    else:
        arity, binders, variables = "unary", "arg", "n"
        params = "[(arg, .nat)]"
        env = "if z = arg then some n else none"
        guard, intro, obtain = "", "_, _, rfl, ?_", "arg, body, shape, law"
        carrier, code, fn, extra = ".int", ".nat", "g", ""
    return f"""
theorem {arity}Meaning :
    ∃ ({binders} : String) (body : IngestTerm),
      extracted = [.func {symbol} [] {params} .nat body] ∧
      {guard}∀ {variables} : Nat, NatMeaning (fun z => {env}) body (_root_.{name} {variables}) := by
  refine ⟨{intro}⟩
  intro {variables}
  unfold _root_.{name}
  exact {law}

def headSide (live : Snapshot) : ApplicationTransport.Side :=
  ⟨{pre}, slice, live, useRows, operandReports, key0, []⟩

theorem {arity}Head (live : Snapshot) {pinned} :
    ApplicationTransport.Head (headSide live) {symbol}
      (.arrow .nat {code}) _root_.{name} := by
  have auth := authenticated live h0
  have lookup : live.toProgram.def? key0 = some decl0 :=
    (LiveLink.lookup auth.1).trans (by rfl)
  have typed : (headSide live).{arity}NatTyped {symbol} = true := by
    have same := congrArg (fun o : Option DefDecl => match o with
      | none => false
      | some d => decide ((Check.infer live.toProgram [] [] (d.body.substTy [])).toOption =
          some (Ty.arrow .int [] {carrier}))) lookup
    exact same.trans (by rfl)
  obtain ⟨{obtain}⟩ := {arity}Meaning
  have member : IngestDecl.func {symbol} [] {params} .nat body ∈ extracted := by
    rw [shape]
    exact .head _
  exact ApplicationTransport.{arity}NatHead (s := headSide live) (name := {symbol})
    ({fn} := _root_.{name}) auth.2 typed member {extra}law"""


def _binary_calls(name, pre, pinned, args, size):
    """Check source evaluation independently, then recover both live closures."""
    symbol = _symbol(name)
    return f"""
theorem binaryCalls (x y : Nat) :
    NatEvaluation.eval extracted {size} {symbol} [x, y] = some (_root_.{name} x y) := rfl
def headSide (live : Snapshot) : ApplicationTransport.Side :=
  ⟨{pre}, slice, live, useRows, operandReports, key0, []⟩
theorem binaryHead (live : Snapshot) {pinned} :
    ApplicationTransport.Head (headSide live) {symbol}
      (.arrow .nat (.arrow .nat .nat)) _root_.{name} := by
  have checked := (authenticated live {args}).1
  have lookup : live.toProgram.def? key0 = some decl0 := by
    simp only [Snapshot.toProgram, rootLookup live h0]
  have typed : Check.infer live.toProgram [] [] (decl0.body.substTy []) =
      .ok (.arrow .int [] (.arrow .int [] .int)) := by
    have refs : (decl0.body.substTy []).refs ⊆ LiveLink.dependencies slice key0 [] [] :=
      by decide +kernel
    refine (infer_local_snapshot (s := slice) (t := live) (Γ := []) (E := [])
      (e := decl0.body.substTy []) (slice.closure_closed (LiveLink.roots key0 [] []))
      ?_ refs (List.nil_subset _)).symm.trans (by rfl)
    intro key member
    obtain ⟨_, a, b⟩ := LiveLink.resolved checked member
    exact a.trans b.symm
  exact ApplicationTransport.binaryNatHeadOfRuns (s := headSide live) (name := {symbol})
    (f := _root_.{name}) lookup typed (fun x y => (execution live {args} x y).1)"""


def _task(t, records, canonical, *, compiler_operands=False, unary_nat_head=False, signed_nat=False):
    ident, name, sha = t["id"], t["name"], t["sha256"]
    # GitTask derives this attribute from the pinned blob. The source receipt
    # and verifyStep still use the digest of the original file bytes.
    lf = getattr(t, "source_lf", sha)
    domain, result = t["domain"], t["result"]
    binary = domain == ["Nat", "Nat"]
    if binary:
        domain = "Nat"
    if not (re.fullmatch("[a-z0-9]{1,24}", ident) and _NAME.fullmatch(name)
            and _NAME.fullmatch(t["module"]) and all(re.fullmatch("[0-9a-f]{64}", h) for h in (sha, lf))
            and (domain, result) in _TYPES):
        raise ValueError("unsupported linked source claim")
    ns = "Expected_" + ident
    cert = "_root_.Certificate_" + ident
    prefix = "lean.eval." + lf + "."
    keys = _keys(t, prefix, records)
    if unary_nat_head and (binary or domain != "Nat" or result != "Nat" or len(keys) != 1):
        raise ValueError("unary Nat head requires a call-free Nat to Nat declaration")
    listed = domain.startswith("List ")
    xs = "x y" if binary else "x"
    frames = ".appArg [input x] (.var 0)" + (", .appArg [input y] (.var 0)" if binary else "")
    src = f"(_root_.{name} {xs})"
    lines = [f"namespace {ns}", "open Noema.Ingest.RecursiveCalls",
             f"def extracted : List IngestDecl := extract_closure% _root_.{name}"]
    proofs = []
    names = []

    def check(label, prop, field=None, term=None):
        witness = term or f"@{cert}.{field or label}"
        proofs.append(f"theorem {label} : {prop} :=\n  {witness}")
        names.append(ns + "." + label)

    check("signature", _signature(name, "Nat → Nat" if binary else domain, result))
    rows = {}
    premises = []
    for i, key in enumerate(keys):
        if set(records[key]) != {"defn"} or not set(_refs(records[key])) <= set(keys):
            raise ValueError("incomplete linked definition closure")
        _require_pure(records[key], key)
        lines.extend([f"def key{i} : String := {_symbol(key)}",
                      f"def wire{i} : Json.J := {_wire(records[key])}",
                      f"def decl{i} : DefDecl := match Api.decObject wire{i} with "
                      "| .ok (.defn d) => d | _ => default"])
        check(f"decoded{i}", f"Api.decObject wire{i} = .ok (.defn decl{i})")
        check(f"encoded{i}", f"Api.encObject (.defn decl{i}) = wire{i}")
        premises.append(f"P.def? key{i} = some decl{i} → ")
        rows[key] = (f"key{i}", f"(SemObject.defn decl{i})")
    # The lowered natural program is stored in canonical key order. Keep
    # root-first binder indices independent of that physical ordering.
    definitions = sorted(rows.items()) if domain == "Nat" else rows.items()
    defs = ", ".join(f"({k}, {obj})" for _, (k, obj) in definitions)
    if listed:
        tag = prefix + "List"
        layout = "ListLayout_" + ident
        lines.extend([f"def tid : String := {_symbol(tag)}",
                      f"def listWire : Json.J := {_wire(records[tag])}"])
        rows[tag] = ("tid", "(SemObject.type (listDefinition tid))")
        check("listDecoded", "Api.decObject listWire = .ok (.type (listDefinition tid))",
              layout + ".decoded")
        check("listEncoded", "Api.encObject (.type (listDefinition tid)) = listWire",
              layout + ".encoded")
        check("listFaithful", "∀ {α : Type} (enc : α → Value), Function.Injective enc → "
              "Function.Injective (listValue tid enc)", layout + ".faithful")
        # The lookup premise is fixed here. Build the proof template's Links
        # record from it, so a vacuous replacement premise cannot slip through.
        check("listTyped", """∀ {α : Type} (P : Program), P.type? tid = some (listDefinition tid) →
    ∀ (a : Ty) (enc : α → Value), (∀ x, ValTy P (enc x) a) →
    ∀ xs, ValTy P (listValue tid enc xs) (.adt tid [a])""",
              term=f"fun {{α}} P h a enc he xs => @{cert}.{layout}.typed α P ⟨h⟩ a enc he xs")
        if domain == "List Nat":
            inp, datum = "listValue tid natValue", "sequence Datum.nat x"
        else:
            inp = "listValue tid (fun y : UInt8 => Value.lit (.u8 y))"
            datum = "sequence Datum.byte x"
        if result == "List Nat":
            check("mapCaptured", _map_claim())
    elif domain == "Nat":
        inp, datum = "natValue", "Datum.nat x"
        # Invoke checks arity and evaluates the body. Lowering erases both
        # Nat and Int to .int, so check the quoted declaration before lowering.
        if binary:
            datum = "Datum.nat x, Datum.nat y"
        if binary and len(keys) == 1:
            check("irSignature", "∃ a b body, extracted = "
                  f"[.func {_symbol(name)} [] [(a, .nat), (b, .nat)] .nat body]", term="⟨_, _, _, rfl⟩")
        elif len(keys) == 1:
            check("irSignature", "∃ arg body, extracted = "
                  f"[.func {_symbol(name)} [] [(arg, .nat)] .nat body]", term="⟨_, _, rfl⟩")
        else:
            check("irSize", f"extracted.length = {len(keys)}", term="rfl")
            for i, key in enumerate(keys):
                decl = key[len(prefix):]
                symbol = _symbol(decl)
                arrow = {"arrow": ["int", [], "int"]}
                two = records[key]["defn"]["ty"] == {"arrow": ["int", [], arrow]}
                if (not two and records[key]["defn"]["ty"] != arrow) or (i == 0 and two != binary):
                    raise ValueError("wrong natural helper signature")
                bind, params = ("a b", "(a, .nat), (b, .nat)") if two else ("a", "(a, .nat)")
                check(f"helperIR{i}" if i else "irSignature",
                      f"∃ {bind} body, extracted.find? (·.name == {symbol}) = "
                      f"some (.func {symbol} [] [{params}] .nat body)",
                      term="⟨_, _, _, rfl⟩" if two else "⟨_, _, rfl⟩")
                if i:
                    signature = "Nat → Nat" if two else "Nat"
                    variables, vs = ("x y", ".nat x, .nat y") if two else ("x", ".nat x")
                    check(f"helperSignature{i}", _signature(decl, signature, "Nat"), term="rfl")
                    check(f"helperSource{i}", f"∀ {variables} : Nat, Call extracted {symbol} [{vs}] "
                          f"(.nat (_root_.{decl} {variables}))")
    else:
        inp, datum = "fun y : Int => Value.lit (.int y)", "Datum.int x"
        if len(keys) == 2:
            helper = keys[1][len(prefix):]
            check("helperSignature", _signature(helper, "Int", "Nat"))
            check("helperSource", f"∀ x : Int, Call extracted {_symbol(helper)} [.int x] "
                  f"(.nat (_root_.{helper} x))")
    for i, (key, (_, obj)) in enumerate(rows.items()):
        raw = canonical[key]
        if type(raw) not in (bytes, list) or not raw or any(
                type(v) is not int or not 0 <= v < 256 for v in raw):
            raise ValueError("invalid canonical linked object bytes")
        lines.append(f"def raw{i} : Canon.Bytes := {list(raw)}")
        check(f"bytes{i}", f"Canon.encObject {obj} = raw{i}")

    entries = ", ".join(f"({k}, {obj})" for _, (k, obj) in sorted(rows.items()))
    out = "natValue" if result == "Nat" else "listValue tid natValue"
    ir_out = f"(.nat {src})" if result == "Nat" else f"(sequence Datum.nat {src})"
    lines.extend([f"def objects : List (ObjId × SemObject) := [{entries}]",
                  "def slice := Snapshot.ofList objects",
                  f"def actual := (Snapshot.ofList [{defs}]).toProgram",
                  f"def input : {domain} → Value := {inp}",
                  f"def output : {result} → Value := {out}",
                  f"def intended ({xs} : {domain}) : Config := .eval (.ref key0 []) [] [{frames}]",
                  f"end {ns}"])
    check("inputFaithful", "Function.Injective input")
    check("outputFaithful", "Function.Injective output")
    pre = _symbol(prefix[:-1])
    roots = "[tid]" if listed else "[]"
    on_input = f"∀ {xs} : {domain}, "
    on_program = "∀ P : Program, " + "".join(premises) + on_input
    on_live = f"∀ live : Snapshot, LiveLink.checkContext slice live key0 [] {roots} = true → "
    source = f"Call extracted {_symbol(name)} [{datum}] {ir_out}"
    lowered = f"translate {pre} extracted = .ok objects"

    def success(program):
        return f"∃ n, (Noema.run {program} n (intended {xs})).1 = .value (output {src})"

    check("agreement", on_program + success("P"))
    check("stored", on_input + success("actual"))
    check("bounded", on_program + f"∀ v : Value, LeanElab.BoundedEval.run P (intended {xs}) = "
          f"some v → v = output {src}")
    check("source", on_input + source)
    check("linked", f"LiveLink.checkLowering {pre} extracted slice slice key0 = true")
    check("lowered", lowered)
    check("closed", f"LiveLink.checkContext slice slice key0 [] {roots} = true")
    check("liveAgreement", on_live + on_input + success("live.toProgram"))
    check("total", on_live + on_input.rstrip() + f"""
    {source} ∧ {lowered} ∧
    ({success("live.toProgram")}) ∧
    ∀ n v, (Noema.run live.toProgram n (intended {xs})).1 = .value v → v = output {src}""")
    # The only live premises are the independently authenticated byte lookups.
    # Bind by key in sorted slice order, never by the producer's object order.
    pins = ".nil"
    for key, (key_name, _) in reversed(sorted(rows.items())):
        index = list(rows).index(key)
        pins = f"(.cons bytes{index} h{index} {pins})"
    pinned = " ".join(f"(h{i} : (live.get? {k}).map Canon.encObject = some raw{i})"
                      for i, (k, _) in enumerate(rows.values()))
    args = " ".join(f"h{i}" for i in range(len(rows)))
    projected = pinned.replace("live.get?", "(LeanElab.Finite.programOfStep step).get?")
    checks = f"""theorem authenticated (live : Snapshot) {pinned} :
    LiveLink.checkContext slice live key0 [] {roots} = true ∧
    LiveLink.checkLowering {pre} extracted slice live key0 = true := by
  have pins : LiveBytes.Pins live objects := {pins}
  exact LiveBytes.checks closed linked pins
theorem execution (live : Snapshot) {pinned} ({xs} : {domain}) :
    ({success("live.toProgram")}) ∧
    ∀ n v, (Noema.run live.toProgram n (intended {xs})).1 = .value v → v = output {src} :=
  (total live (authenticated live {args}).1 {xs}).2.2"""
    names.extend([ns + ".authenticated", ns + ".execution"])
    if not listed:
        # The original compiler terms and decoded kernel bodies are traversed
        # independently. Transport the complete lists with canonical lookups.
        checks += f"""
def compilerUses : CallOccurrences.Compiler := compiler_uses% _root_.{name}
def useRows := (CallOccurrences.inventory {pre} extracted compilerUses slice).getD []
theorem orderedUses (live : Snapshot) {pinned} :
    Forall2 (CallOccurrences.Corresponds {pre} extracted compilerUses live) extracted useRows := by
  have pins : LiveBytes.Pins live objects := {pins}
  have ok : CallOccurrences.reconcile {pre} extracted compilerUses slice useRows = true := rfl
  exact (CallOccurrences.reconcile_sound
    (fun _ _ h => LiveBytes.Pins.lookup (slice := slice) pins h) ok).2.2.2"""
        checks += operand_evidence(prefix, keys, records, live_pins=(pinned, pins),
                                   compiler_root=name if compiler_operands else None)
        names.extend([ns + ".orderedUses", ns + ".orderedArguments"])
        if compiler_operands:
            names.append(ns + ".compilerArguments")
    if domain == "Nat":
        checks += """
private theorem rootLookup (live : Snapshot)
    (h0 : (live.get? key0).map Canon.encObject = some raw0) :
    live.get? key0 = some (.defn decl0) := by
  obtain ⟨o, h, enc⟩ := Option.map_eq_some_iff.mp h0
  exact h.trans (congrArg some (Canon.encObject_injective (enc.trans bytes0.symm)))"""
    if binary:
        decl = records[keys[0]]["defn"]
        arrow = {"arrow": ["int", [], "int"]}
        fn = decl.get("body", {}).get("fn")
        inner = fn.get("body", {}).get("fn") if type(fn) is dict else None
        if (type(decl.get("params")) is not int or decl["params"] != 0 or
                decl.get("ty") != {"arrow": ["int", [], arrow]} or type(inner) is not dict or
                fn.get("dom") != "int" or fn.get("cod") != arrow or inner.get("dom") != "int" or
                inner.get("cod") != "int"):
            raise ValueError("expected a pure curried binary Nat head")
        if len(keys) == 1:
            law = _nat_meaning(inner.get("body"), binary=True)
            checks += _nat_head(name, pre, pinned, law, binary=True)
            names.append(ns + ".binaryMeaning")
        else:
            checks += _binary_calls(name, pre, pinned, args, len(keys))
            names.append(ns + ".binaryCalls")
        names.append(ns + ".binaryHead")
    elif unary_nat_head:
        decl = records[keys[0]]["defn"]
        fn = decl.get("body", {}).get("fn")
        if (decl.get("params") != 0 or decl.get("ty") != {"arrow": ["int", [], "int"]} or
                type(fn) is not dict or fn.get("dom") != "int" or fn.get("cod") != "int"):
            raise ValueError("expected a pure unary Nat head")
        checks += _nat_head(name, pre, pinned, _unary_meaning(fn.get("body")))
        names.extend([ns + ".unaryMeaning", ns + ".unaryHead"])
    checks += f"""
theorem allFuel (live : Snapshot) {pinned} ({xs} : {domain}) :
    Application.Returns live.toProgram (intended {xs}) (output {src}) :=
  Application.returns (execution live {args} {xs}).1"""
    names.extend([ns + ".allFuel", ns + ".invocation"])
    if domain == "Nat":
        # Fix the entire table from the independent source challenge and raw
        # executable content. No table, carrier, decoding or success oracle
        # is selected by the proof searcher or by a sampled call.
        path = t["path"]
        if not re.fullmatch(r"[a-zA-Z0-9_.'/-]+", path):
            raise ValueError("unsupported natural source path")
        content = _symbol(sha256(bytes(canonical[keys[0]])).hexdigest())
        table = "binaryNatTable" if binary else "natTable"
        prepare = "prepare_binaryNat" if binary else "prepare_nat"
        inputs = "[input x, input y]" if binary else "[input x]"
        wire = "[Api.encValue (input x), Api.encValue (input y)]" if binary else "[Api.encValue (input x)]"
        ty = ".arrow .int [] (.arrow .int [] .int)" if binary else ".arrow .int [] .int"
        domains = "[.int, .int]" if binary else "[.int]"
        typed_args = ".cons (.lit (l := .int (.ofNat x))) " + (
            "(.cons (.lit (l := .int (.ofNat y))) .nil)" if binary else ".nil")
        checks += f"""
-- Nat is represented by precisely the nonnegative integers. Negative machine
-- values are outside this source domain, even though their erased type is int.
theorem natCoverage (live : Snapshot) {pinned} :
    live.get? key0 = some (.defn decl0) ∧ decl0.params = 0 ∧ decl0.ty = {ty} ∧
    Function.Injective input ∧ Function.Injective output ∧
    (∀ v, (∃ n, input n = v) ↔ ∃ i : Int, 0 ≤ i ∧ v = .lit (.int i)) ∧
    ∀ {xs} : Nat, ValsTy live.toProgram {inputs} {domains} ∧
      ValTy live.toProgram (output {src}) .int ∧ {source} ∧ {lowered} ∧
      ({success("live.toProgram")}) := by
  refine ⟨rootLookup live h0, rfl, rfl,
    inputFaithful, outputFaithful, ?_, ?_⟩
  · intro v
    constructor
    · rintro ⟨n, rfl⟩
      exact ⟨.ofNat n, Int.natCast_nonneg n, rfl⟩
    · rintro ⟨i, hi, rfl⟩
      exact ⟨i.toNat, congrArg (fun z => Value.lit (.int z)) (Int.toNat_of_nonneg hi)⟩
  · intro {xs}
    exact ⟨{typed_args}, .lit (l := .int (.ofNat {src})), source {xs}, lowered,
      (execution live {args} {xs}).1⟩
def table : DataVal := LeanElab.Finite.{table} {_symbol(name)} key0 {content}
theorem prepared (live : Snapshot) {pinned} ({xs} : Nat) :
    LeanElab.Finite.prepare live table {wire} =
      .ok (some ⟨key0, {inputs}, .int, none⟩) := by
  have found := (natCoverage live {args}).1
  exact LeanElab.Finite.{prepare} (body := decl0.body) found {_symbol(name)} {content} {xs}
theorem invocation (live : Snapshot) {pinned} ({xs} : Nat) :
    LeanElab.Finite.invoke live table {wire} =
      match LeanElab.BoundedEval.run live.toProgram (intended {xs}) with
      | none => .error "checked call exceeded the execution bound"
      | some _ => .ok (.obj [("args", .arr {wire}),
          ("result", Api.encValue (output {src}))]) := by
  have exactCall := LeanElab.Finite.invoke_exact (out := output {src})
    (prepared live {args} {xs}) (fun _ h =>
      call_unique (execution live {args} {xs}).1 (LeanElab.BoundedEval.run_sound h).choose_spec)
  exact exactCall
theorem boundForAll (step : Snapshot) {projected}
    (link k : String) (bytes : ByteArray) (ty : Ty) (proof : DataVal) (others : List String)
    (verified : LeanElab.Proof.verifyStep step {json.dumps(path)} {_symbol(sha)} link k bytes = .ok ())
    (checked : step.get? k = some (.value ⟨ty, proof⟩))
    (programs : LeanElab.Proof.checkPrograms (some proof)
      (LeanElab.Finite.tableKey table :: others) = .ok ())
    (storedTable : step.get? (LeanElab.Finite.tableKey table) =
      some (LeanElab.Finite.tableObject table))
    (replay : ∃ desc, LeanElab.Finite.replay (LeanElab.Finite.programOfStep step) table = .ok desc) :
    ∀ {xs} : Nat, LeanElab.Application.Bound step {_symbol(sha)} {_symbol(name)}
      table ⟨key0, {inputs}, .int, none⟩ := by
  intro {xs}
  exact ⟨⟨_, _, _, _, _, _, _, verified, checked, programs⟩, storedTable,
    ⟨_, _, _, rfl⟩, replay, prepared (LeanElab.Finite.programOfStep step) {args} {xs}⟩"""
        names.extend([ns + ".natCoverage", ns + ".prepared", ns + ".boundForAll"])
    else:
        checks += f"""
theorem invocation (step : Snapshot) {projected} (x : {domain})
    (table : DataVal) (ty : Ty) (layout : Option LeanElab.Structural.Layout)
    (bound : LeanElab.Application.Bound step {_symbol(sha)} {_symbol(name)}
      table ⟨key0, [input x], ty, layout⟩) :
    LeanElab.Application.Reply step table ⟨key0, [input x], ty, layout⟩ (output {src}) :=
  LeanElab.Application.invocation bound
    (allFuel (LeanElab.Finite.programOfStep step) {args} x)"""
    if result == "List Nat":
        checks += f"""
theorem applications (live : Snapshot) {pinned} (n : Nat) (ys : List Nat) :
    Application.MapAgreement {pre} extracted slice live tid key1 n ys := by
  have pins : LiveBytes.Pins live objects := {pins}
  exact Application.linked_map linked pins rfl (by decide) rfl rfl rfl rfl n ys
theorem separates (live : Snapshot) {pinned} (n m : Nat) (hne : n ≠ m) (f g : Value)
    (hf : (Application.mapper tid).Rel live.toProgram (List.map (Nat.add n)) f)
    (hg : (Application.mapper tid).Rel live.toProgram (List.map (Nat.add m)) g) :
    Application.Returns live.toProgram (.ret (input [0]) [.appFun f]) (output [n]) ∧
    Application.Returns live.toProgram (.ret (input [0]) [.appFun g]) (output [m]) ∧ f ≠ g := by
  have pins : LiveBytes.Pins live objects := {pins}
  have layout : slice.get? tid = some (.type (listDefinition tid)) := rfl
  have ht : live.toProgram.type? tid = some (listDefinition tid) := by
    simp [Snapshot.toProgram, LiveBytes.Pins.lookup (slice := slice) pins layout]
  exact Application.distinguish ht hne hf hg"""
        names.extend([ns + ".applications", ns + ".separates"])
    if domain == "Int":
        checks += f"""
theorem coverage (live : Snapshot) {pinned} (origin : SourceDecl) :
    FormalCoverage.AllInputs live key0 origin (FormalCoverage.intNatSpec _root_.{name} decl0) :=
  FormalCoverage.intNat_allInputs rfl rfl (fun x => (execution live {args} x).1)"""
        names.append(ns + ".coverage")
    if signed_nat:
        from signed_application import emit as emit_signed
        if domain != "Nat" or result != "Nat":
            raise ValueError("signed extension requires unary or binary natural arithmetic")
        extension, labels = emit_signed(name, prefix, keys, records, pinned, args)
        checks += extension
        names.extend(ns + "." + label for label in labels)
    replay = [f"namespace {ns}", "open Noema.Ingest.RecursiveCalls", *proofs, checks, f"end {ns}"]
    replay.extend("#print axioms " + label for label in names)
    return "\n".join(lines), "\n".join(replay), names, set(rows)


def emit(batch, records, canonical, *, compiler_operands=False, unary_nat_head=False, signed_nat=False):
    """Return (trusted prologue, trusted replay, replay audit names) as text and a list."""
    if not batch["tasks"] or canonical is None or set(canonical) != set(records):
        raise ValueError("missing linked obligations or canonical evidence")
    # Plugin theorems live outside the pure Noema audit root. Require their
    # own axiom reports as well as those for each generated specialization.
    names = ["LeanElab.Finite.invoke_sound", "LeanElab.Finite.invoke_exact",
             "LeanElab.Application.invocation"]
    if compiler_operands:
        if any(t["domain"] not in ("Nat", ["Nat", "Nat"]) or t["result"] != "Nat" for t in batch["tasks"]):
            raise ValueError("compiler operands require natural arithmetic")
        names.append("LeanElab.CallOperands.linked")
    if any(t["domain"] == "Nat" for t in batch["tasks"]):
        names.append("LeanElab.Finite.prepare_nat")
    if any(t["domain"] == ["Nat", "Nat"] for t in batch["tasks"]):
        names.extend(["LeanElab.Finite.binaryNatTable_eq_pack", "LeanElab.Finite.prepare_binaryNat"])
    before, after = [], ["#print axioms " + name for name in names]
    seen, covered = set(), set()
    for t in batch["tasks"]:
        if t["id"] in seen:
            raise ValueError("duplicate linked challenge")
        seen.add(t["id"])
        prologue, replay, audits, members = _task(t, records, canonical, compiler_operands=compiler_operands,
                                                 unary_nat_head=unary_nat_head, signed_nat=signed_nat)
        covered.update(members)
        before.append(prologue)
        after.append(replay)
        names.extend(audits)
    if set(records) != covered:
        raise ValueError("unreachable linked program member")
    return "\n".join(before) + "\n", "\n".join(after) + "\n", names
