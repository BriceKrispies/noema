"""Generate all combinations, or reduce previously observed counterexamples.

    python generate.py
    python generate.py --minimize OUT/results.tsv

Reduction never reruns user code. A minimum is relative to the evaluated
feature subsets within one family, not a proof of source-level minimality.
The emitted functions are the permanent reproducers in equivalenceAttack.ts.
"""
import argparse
import json
from collections import Counter
from pathlib import Path

ROOT = Path(__file__).resolve().parent
SOURCE = "src/equivalenceAttack.ts"
FEATURES = ("computed", "detached", "mutate")


def symbol(name, computed, detached, mutate):
    # The replacement returns the very same symbol. Only the number of
    # replacement calls distinguishes an incorrect second lookup.
    method = 'Symbol["for"]' if computed else "Symbol.for"
    prelude = f"  const acquire = {method};\n" if detached else ""
    target = "acquire" if detached else method
    if not mutate:
        return f'''export function {name}() {{
  const expected: symbol = Symbol.for("stable");
{prelude}  return {target}("stable") === expected;
}}'''
    return f'''export function {name}() {{
  const saved = Symbol.for;
  const expected: symbol = saved("stable");
  const log: string[] = [];
{prelude}  try {{
    const first: symbol = {target}((Reflect.set(Symbol, "for", () => {{
      log.push("call");
      return expected;
    }}), "stable"));
    const second: symbol = Symbol.for("stable");
    return first === expected && second === expected && log.length === 1;
  }} finally {{
    Reflect.set(Symbol, "for", saved);
  }}
}}'''


def regexp(name, computed, detached, mutate):
    method = 'rx["exec"]' if computed else "rx.exec"
    prelude = f"  const acquire = {method};\n" if detached else ""
    target = "acquire.call(rx, " if detached else method + "("
    arg = '(Reflect.set(rx, "exec", () => null), "ab")' if mutate else '"ab"'
    # Both paths return null for the second call. The intrinsic resets
    # lastIndex on a miss; the replacement leaves the cursor untouched.
    return f'''export function {name}() {{
  const rx = /a/g;
{prelude}  const first = {target}{arg});
  const after = rx.lastIndex;
  const second = rx.exec("ab");
  return first !== null && first.index === 0 && after === 1 &&
    second === null && rx.lastIndex === {int(mutate)};
}}'''


def spread(name, computed, detached, mutate):
    # A cast changes only the checker's view. Both iterator paths must
    # throw before the element following the spread is evaluated.
    key = 'Symbol["iterator"]' if computed else 'Symbol.iterator'
    source = 'alias' if detached else 'a'
    prelude = '  const alias = a as unknown as string;\n' if detached else ''
    getter = ('value: undefined' if not mutate else
              'get() { log.s += "i"; throw marker; }')
    caught = 'e === marker' if mutate else 'e instanceof TypeError'
    trace = 'i' if mutate else ''
    return f'''export function {name}() {{
  const a = ["x"];
  const marker = {{}};
  const log = {{s: ""}};
{prelude}  Object.defineProperty(a, {key}, {{{getter}}});
  try {{
    const b = [...({source}), (log.s += "e", "y")];
    return b.length < 0;
  }} catch (e) {{
    return {caught} && log.s === "{trace}";
  }}
}}'''


def frozen(name, computed, detached, mutate):
    key = '"fl" + "at"' if computed else '"flat"'
    target = 'alias' if detached else 'a'
    prelude = '  const alias = a;\n' if detached else ''
    freeze = f'Object.defineProperty({target}, {key}, {{configurable:false, set(_v:unknown) {{}}}});'
    before = '' if mutate else freeze
    during = freeze if mutate else ''
    return f'''export function {name}() {{
  const a = [[3]];
  const log = {{s:""}};
{prelude}  {before}
  const p = new Proxy(a, {{get() {{
    log.s += "g";
    {during}
    return null;
  }}}});
  try {{
    p.flat((log.s += "a", 1));
    return false;
  }} catch (e) {{
    return e instanceof TypeError && log.s === "g";
  }}
}}'''


def prepared(name, computed, detached, mutate):
    # The property read captures a particular function before the iterator
    # opens. The receiver and method can both change before invocation.
    prop = '["run"]' if computed else '.run'
    acquire = f"const fn = box{prop};" if detached else ""
    target = "fn.call(box, " if detached else f"box{prop}("
    side = 'xs[0] = 8, box.n = 2, ' if mutate else ''
    return f"""export function {name}() {{
  const log = {{s: ""}};
  const xs: [number] = [3];
  const box = {{n: 1, run(this: {{n: number}}, a: number, b: number) {{
    log.s += "f";
    return this.n * 100 + a * 10 + b;
  }}}};
  {acquire}
  const answer = {target}...xs, ({side}Reflect.set(box, "run", () => 0), log.s += "a", 4));
  return answer === {234 if mutate else 134} && box.run(0, 0) === 0 && log.s === "af";
}}"""


def programs():
    for family in (symbol, regexp, spread, frozen, prepared):
        for mask in range(1 << len(FEATURES)):
            key = f"equiv-{family.__name__}-{mask}"
            name = f"equiv_{family.__name__}_{mask}"
            flags = [bool(mask & (1 << i)) for i in range(len(FEATURES))]
            yield key, family.__name__, mask, name, "\n".join(line.rstrip() for line in family(name, *flags).splitlines() if line.strip())


def generate():
    bodies = ["// Generated by generate.py. Bits 1, 2 and 4 select computed keys, aliases or casts, and observable mutation."]
    lines = []
    for key, _, _, name, source in programs():
        bodies.append(source)
        lines.append(f"{key}\t{SOURCE}:{name}")
    (ROOT / SOURCE).write_bytes(("\n\n".join(bodies) + "\n").encode())
    (ROOT / "equivalenceAttack.tsv").write_bytes(("\n".join(lines) + "\n").encode())


def minimize(path):
    by_id = {key: (family, mask, source) for key, family, mask, _, source in programs()}
    seen, wrong = {}, {}
    for row in path.read_text(encoding="utf-8").splitlines():
        key, state, actual = row.split("\t", 2)
        if key not in by_id:
            continue
        if key in seen or state not in {"agree", "wrong", "refused"}:
            raise ValueError(f"duplicate result or invalid status for {key}")
        if state == "wrong" and actual.startswith(("fail:", "stuck:", "nohost", "timeout")):
            state = "incomplete"
        seen[key] = state
        if state == "wrong":
            family, mask, source = by_id[key]
            wrong[family, mask] = dict(id=key, source=source, actual=actual)
    if set(by_id) != set(seen):
        raise ValueError(f"missing results for {sorted(set(by_id) - set(seen))}")
    minima = []
    for (family, mask), result in sorted(wrong.items()):
        if any(f == family and other != mask and other & mask == other for f, other in wrong):
            continue
        labels = ("computed", "cast", "throwing-getter") if family == "spread" else FEATURES
        result["features"] = [feat for i, feat in enumerate(labels) if mask & (1 << i)]
        minima.append(result)
    print(json.dumps({"counts": Counter(seen.values()), "minimal_disagreements": minima}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--minimize", type=Path)
    args = parser.parse_args()
    if args.minimize is None:
        generate()
    else:
        minimize(args.minimize)
