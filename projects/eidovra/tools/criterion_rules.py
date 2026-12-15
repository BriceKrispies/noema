"""Static anti-tautology and harness rules of the formal criteria (AC-VER-023.6; design docs/design/criterion-harness.md,
decisions ADR-1645).

Each rule reads the spec text only (no translation), so it runs inside `tools/specval.py --check`:

    criterion.harness-name             R1  a generator (`gen.*`), a case type (`*_case`), an undefined `fx.*`, `obs.*`,
                                           `fixture.*` or `oracle.*` name, or an undefined name applied to a fixture
                                           (a variable bound by `X is fixture.*`, or `state(X)` of one)
    criterion.subject-takes-fixture    R1  a definition outside the vocabulary whose signature takes a `fixture_sprite`
    criterion.guard-in-claim           R4' a claim that runs `cmd:X` (directly or through `fx.stroke`, `fx.preview`) and also
                                           names a guard predicate of the decision table of `cmd:X`
    criterion.no-anchor                R7  a claim with no comparison against a concrete value (a literal, or constructors of
                                           literals); a claim whose evidence is only `static(..)` is a tool check and exempt
    criterion.table-path-observation   F4  a claim that applies a `cmd:` table directly (not through `fx.*`) and observes
                                           the composite or the effects, which only the app's command path produces
    fixture.internal-call              F1  a `fixture.*` definition that calls a definition other than `cmd:`, `qry:`,
                                           `fx.*`, `obs.*`, `fixture.*`, constructors and primitives
    fixture.not-a-state                F5  a `fixture.*` definition that returns something other than a fixture record or a
                                           state, or that takes an `app_state`
    fixture.no-record                  F6  a `fixture.<words>` definition with no `FIX-<WORDS>` record in the spec
    criterion.fixed-fixture-size       D3  a quantified claim whose every fixture is built at one literal sprite size
    criterion.input-narrower-than-text D2  a claim whose text names pressure, tilt, velocity or the eraser end while its
                                           strokes are mouse gestures (`fx.stroke_input`) with no sample changed

D1 (both sides of every bound the text names) is not checked here: which literal of a claim is the bound of which phrase
needs the reading of the text; the runner's domain histogram (G2) and `fidelity` command report it.

The committed tree is checked against a ratchet baseline, `tools/criterion-rules-baseline.tsv` (`rule<TAB>subject<TAB>name`):
a finding not in the baseline is an error, and a baseline line no finding matches is an error too, so the baseline can only
shrink. `python tools/criterion_rules.py --shrink-baseline` drops the lines no finding matches. A tree given by
`--spec-root` (the negative fixtures) has no baseline: every finding is an error.
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
BASELINE = ROOT / "tools" / "criterion-rules-baseline.tsv"
TAG = "AC-VER-023.6"

VOCAB = ("fx.", "obs.", "fixture.", "oracle.")
PRIM = {"array", "f64", "str", "int", "u8", "u16", "u32", "u64", "i8", "i16", "i32", "i64", "i128", "v2", "v3", "bytes",
        "map", "set", "option", "bool", "char", "limit"}
STATE_TYPES = {"fixture_sprite", "app_state"}
NAME = re.compile(r"(?<![\w.:$])((?:cmd|qry):[a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)*|[a-z_][a-z0-9_]*(?:\.[a-z_][a-z0-9_]*)+)\(")
HEAD = re.compile(r"^(#{2,5}) ((?:AC|INV)-[A-Z]+-\d+(?:\.\d+)?)\b")
TABLE_HEAD = re.compile(r"^#{2,5} ((?:cmd|qry):[a-z_][a-z0-9_.]*)")
DEF = re.compile(r"^def (\S+) :: (.+?)\.?\s*$")
FENCE = re.compile(r"^```(\w+)?(?: (\S+))?\s*$")


class Finding:
    def __init__(self, rule, subject, name, path, line, msg):
        self.rule, self.subject, self.name, self.path, self.line, self.msg = rule, subject, name, path, line, msg

    def key(self):
        return (self.rule, self.subject, self.name)


# ---------------------------------------------------------------------------------------------
# reading the tree
# ---------------------------------------------------------------------------------------------

class Tree:
    def __init__(self, spec: Path):
        self.spec = spec
        self.defs: dict[str, tuple[str, int, str]] = {}          # name -> (path, line, signature)
        self.def_bodies: dict[str, str] = {}                     # name -> body text
        self.tables: set[str] = set()                            # cmd:x / qry:x with a heading
        self.guards: dict[str, set[str]] = {}                    # cmd:x -> guard predicate names
        self.criteria: list[dict] = []                           # id, path, line, prose, formal
        texts = []
        for p in sorted(spec.rglob("*.md")):
            rel = p.relative_to(spec).as_posix()
            t = p.read_text(encoding="utf-8")
            texts.append(t)
            self._read(rel, t.splitlines())
        self.text = "\n".join(texts)

    def _read(self, rel, lines):
        fence = None
        cur_def = None
        crit = None
        table = None
        for i, ln in enumerate(lines, 1):
            m = FENCE.match(ln)
            if m and fence is None and ln.startswith("```") and ln.strip() != "```":
                fence = m.group(1) or ""
                if fence == "formal" and crit is not None and crit.get("formal") is None:
                    crit["formal"] = ""
                    crit["formal_line"] = i
                continue
            if ln.strip() == "```" and fence is not None:
                fence, cur_def = None, None
                continue
            if fence is not None:
                if fence == "noema":
                    d = DEF.match(ln)
                    if d:
                        cur_def = d.group(1)
                        self.defs.setdefault(cur_def, (rel, i, d.group(2)))
                        self.def_bodies.setdefault(cur_def, "")
                    elif cur_def:
                        self.def_bodies[cur_def] += ln + "\n"
                elif fence == "formal" and crit is not None and crit.get("formal_line") and not crit.get("closed"):
                    crit["formal"] += ln + "\n"
                continue
            if crit is not None and crit.get("formal_line") and not crit.get("closed"):
                crit["closed"] = True
            h = HEAD.match(ln)
            if h:
                crit = {"id": h.group(2), "path": rel, "line": i, "prose": "", "formal": None}
                self.criteria.append(crit)
                table = None
                continue
            t = TABLE_HEAD.match(ln)
            if t:
                table = t.group(1)
                self.tables.add(table)
                crit = None
                continue
            if ln.startswith("#"):
                table = None
                crit = None
                continue
            if crit is not None and ln.startswith(("- **Criterion:**", "- **Statement:**")):
                crit["prose"] += ln
            if table and re.match(r"^\| *\d+ *\| *`", ln):
                cell = ln.split("|")[2]
                for g in re.findall(r"\b([a-z_]+(?:\.[a-z_0-9]+)+)\(", cell):
                    if g.split(".")[0] not in PRIM:
                        self.guards.setdefault(table, set()).add(g)
        self.criteria = [c for c in self.criteria if c.get("formal")]

    def defined(self, name: str) -> bool:
        if name in self.defs or name in self.tables:
            return True
        if name.startswith("cmd:") and name.endswith(".result") and name[:-len(".result")] in self.tables:
            return True
        return name.split(".")[0] in PRIM


# ---------------------------------------------------------------------------------------------
# term helpers
# ---------------------------------------------------------------------------------------------

def _strip_strings(s: str) -> str:
    """String and number literals become the numeral 0, so a literal is ground and never read as a name."""
    s = re.sub(r'"(?:[^"\\]|\\.)*"', "0", s)
    return re.sub(r"(?<![A-Za-z_0-9.])\d+(?:\.\d+)?(?:[eE][-+]?\d+)?", "0", s)


def _args_at(text: str, i: int) -> list[str]:
    """The top-level arguments of the call whose `(` is at text[i]."""
    depth, cur, out = 0, [], []
    for j in range(i, len(text)):
        c = text[j]
        if c in "([{":
            depth += 1
            if depth == 1:
                continue
        elif c in ")]}":
            depth -= 1
            if depth == 0:
                out.append("".join(cur).strip())
                return out
        if c == "," and depth == 1:
            out.append("".join(cur).strip())
            cur = []
        else:
            cur.append(c)
    return out


STOP_WORDS = (" and ", " or ", " => ", " -> ", ";")
OPS = re.compile(r"(\\==|==|=<|>=|~~|(?<![=<>-])<(?![=-])|(?<![=<>-])>(?![=]))")


def _operand(text: str, i: int, step: int) -> str:
    depth, j = 0, i
    while 0 <= j < len(text):
        c = text[j]
        if step > 0:
            if c in "([{":
                depth += 1
            elif c in ")]}":
                if depth == 0:
                    break
                depth -= 1
            elif depth == 0 and (c == "," or any(text.startswith(w, j) for w in STOP_WORDS)):
                break
        else:
            if c in ")]}":
                depth += 1
            elif c in "([{":
                if depth == 0:
                    break
                depth -= 1
            elif depth == 0 and (c == "," or any(text.startswith(w, j - len(w) + 1) for w in STOP_WORDS)):
                break
        j += step
    return text[i:j] if step > 0 else text[j + 1:i + 1]


def _ground(term: str) -> bool:
    t = _strip_strings(term).strip()
    if not t:
        return False
    for m in re.finditer(r"[A-Za-z_][A-Za-z0-9_.:]*", t):
        w = m.group(0)
        after = t[m.end():m.end() + 1]
        if w in ("true", "false"):
            continue
        if w[0].isupper() and after == "(":
            continue                     # a constructor
        return False                     # a variable, a function or a defined constant
    return True


def anchored(formal: str) -> bool:
    body = _strip_strings(formal.split("evidence :=")[0])
    for m in OPS.finditer(body):
        left = _operand(body, m.start() - 1, -1)
        right = _operand(body, m.end(), 1)
        if _ground(left) or _ground(right):
            return True
    return False


def calls(text: str):
    for m in NAME.finditer(text):
        yield m.group(1), m.end() - 1


# ---------------------------------------------------------------------------------------------
# the rules
# ---------------------------------------------------------------------------------------------

def findings(tree: Tree) -> list[Finding]:
    out: list[Finding] = []

    def add(rule, subject, name, path, line, msg):
        out.append(Finding(rule, subject, name, path, line, msg))

    for c in tree.criteria:
        cid, path, line, f = c["id"], c["path"], c["line"], c["formal"]
        body = f.split("evidence :=")[0]
        evidence = f.split("evidence :=")[1] if "evidence :=" in f else ""
        fixvars = set(re.findall(r"\b([A-Z]\w*) is fixture\.", body))
        seen = set()
        for g in re.findall(r"\bgen\.[A-Za-z_]\w*", f):
            if g not in seen:
                seen.add(g)
                add("criterion.harness-name", cid, g, path, line, f"{cid} names the generator {g} (R1)")
        for t in re.findall(r"\ball\(\s*[A-Z]\w*\s*,\s*([a-z_]\w*_case)\b", body):
            if t not in seen:
                seen.add(t)
                add("criterion.harness-name", cid, t, path, line, f"{cid} quantifies over the case type {t} (R1)")
        for name, i in calls(body):
            if name in seen or tree.defined(name):
                continue
            if name.startswith(VOCAB):
                seen.add(name)
                add("criterion.harness-name", cid, name, path, line, f"{cid} uses {name}, which the vocabulary does not define (R1)")
                continue
            args = _args_at(body, i)
            if fixvars and any(a in fixvars or re.fullmatch(r"state\((\w+)\)", a) and re.fullmatch(r"state\((\w+)\)", a).group(1) in fixvars
                               for a in args):
                seen.add(name)
                add("criterion.harness-name", cid, name, path, line,
                    f"{cid} applies {name}, which nothing defines, to a fixture (R1)")
        ran = {n for n, _ in calls(body) if n.startswith("cmd:") or n.startswith("qry:")}
        ran = {n[:-len(".result")] if n.endswith(".result") else n for n in ran}
        if re.search(r"\bfx\.stroke(?:_receipt)?\(", body):
            ran.add("cmd:draw.stroke")
        if re.search(r"\bfx\.preview\(", body):
            ran.add("qry:draw.preview")
        named = {n for n, _ in calls(body)}
        for t in sorted(ran):
            for g in sorted(tree.guards.get(t, ())):
                if g in named:
                    add("criterion.guard-in-claim", cid, g, path, line,
                        f"{cid} runs {t} and names its guard {g}: a mutant of the guard changes both sides (R4')")
        if not anchored(f) and not (evidence.strip() and all(e.strip().startswith("static(")
                                                             for e in re.split(r",\s*(?=static\(|exhaustive|sampled|universal|concrete)", evidence.strip().strip("[].\n ")))):
            add("criterion.no-anchor", cid, "-", path, line,
                f"{cid} compares with no concrete value: a pass on a relation alone is not verified (R7)")
        direct = [n for n, _ in calls(body) if n.startswith("cmd:") and not n.endswith(".result")]
        if direct and re.search(r"\b(obs\.composite|fx\.effects)\(", body):
            add("criterion.table-path-observation", cid, direct[0], path, line,
                f"{cid} applies {direct[0]} without the app's command path and observes the composite or the effects (F4)")
        if "all(" in body:
            sizes = re.findall(r"fixture\.\w+\(\s*SpriteSize\(([^()]*)\)", body)
            if sizes and all(re.fullmatch(r"\s*\d+\s*,\s*\d+\s*", s) for s in sizes) and \
                    not re.search(r"fixture\.\w+\(\s*(?!SpriteSize\()", body.replace("fixture.target", "")):
                add("criterion.fixed-fixture-size", cid, "-", path, line,
                    f"{cid} quantifies, but every fixture it starts from has one literal sprite size (D3)")
        if re.search(r"\b(pressure|tilt|velocity|eraser end)\b", c["prose"], re.I) and "fx.stroke_input(" in body and \
                not re.search(r"\bfx\.(sample_\w+|with_points|with_sample|pen_points)\(", body):
            add("criterion.input-narrower-than-text", cid, "-", path, line,
                f"{cid} names pressure, tilt, velocity or the eraser end, but its strokes are unchanged mouse gestures (D2)")

    for name, (path, line, sig) in tree.defs.items():
        if not name.startswith(VOCAB) and "fixture_sprite" in sig:
            add("criterion.subject-takes-fixture", name, "-", path, line,
                f"{name} takes a fixture_sprite: no domain definition takes a fixture (R1)")
        if not name.startswith("fixture."):
            continue
        parts = [p.strip() for p in re.split(r"->(?![^(]*\))", sig)]
        ret, params = parts[-1], parts[:-1]
        if not (ret in STATE_TYPES or ret.startswith("fixture_")) or "app_state" in params:
            add("fixture.not-a-state", name, "-", path, line,
                f"{name} returns {ret} or takes an app_state: a fixture is a state built by commands (F5)")
        for callee, _ in calls(tree.def_bodies.get(name, "")):
            if callee.startswith(("cmd:", "qry:") + VOCAB) or callee.split(".")[0] in PRIM:
                continue
            add("fixture.internal-call", name, callee, path, line,
                f"{name} calls {callee}: a fixture calls only commands, queries and the vocabulary (F1)")
        rec = "FIX-" + name[len("fixture."):].upper().replace("_", "-")
        if not re.search(re.escape(rec) + r"\b", tree.text):
            add("fixture.no-record", name, rec, path, line, f"{name} has no {rec} record of facts (F6)")
    seen, uniq = set(), []
    for f in out:
        if f.key() not in seen:
            seen.add(f.key())
            uniq.append(f)
    return uniq


# ---------------------------------------------------------------------------------------------
# the ratchet
# ---------------------------------------------------------------------------------------------

def read_baseline(path: Path = BASELINE) -> set[tuple[str, str, str]]:
    if not path.exists():
        return set()
    out = set()
    for ln in path.read_text(encoding="utf-8").splitlines():
        if ln.strip() and not ln.startswith("#"):
            r = ln.split("\t")
            out.add((r[0], r[1], r[2]))
    return out


def write_baseline(keys, path: Path = BASELINE):
    head = "# rule\tsubject\tname: the findings of tools/criterion_rules.py the committed tree still has (AC-VER-023.6).\n" \
           "# The file only shrinks: a new finding is an error, and so is a line no finding matches.\n"
    path.write_text(head + "".join("\t".join(k) + "\n" for k in sorted(keys)), encoding="utf-8", newline="\n")


def check(spec: Path, errors: list, err_cls, use_baseline: bool) -> str:
    tree = Tree(spec)
    found = findings(tree)
    base = read_baseline() if use_baseline else set()
    keys = {f.key() for f in found}
    new = [f for f in found if f.key() not in base]
    for f in new:
        errors.append(err_cls(f.path, f.line, f"{f.rule}: {f.msg}", TAG))
    stale = sorted(base - keys)
    for k in stale:
        errors.append(err_cls("tools/criterion-rules-baseline.tsv", 1,
                              f"baseline line {'/'.join(k)} matches no finding: remove it "
                              f"(python tools/criterion_rules.py --shrink-baseline)", TAG))
    by = {}
    for f in found:
        by[f.rule] = by.get(f.rule, 0) + 1
    return "criterion rules: " + ", ".join(f"{k}={v}" for k, v in sorted(by.items())) + \
           f" ({len(found)} findings, {len(base & keys)} in the baseline, {len(new)} new)"


def main():
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    spec = ROOT / "spec"
    found = findings(Tree(spec))
    if "--shrink-baseline" in sys.argv:
        base = read_baseline()
        keep = base & {f.key() for f in found}
        write_baseline(keep)
        print(f"baseline: {len(base)} -> {len(keep)} lines")
    elif "--init-baseline" in sys.argv:
        write_baseline({f.key() for f in found})
        print(f"baseline: {len(found)} lines")
    else:
        for f in found:
            print(f"{f.path}:{f.line}\t{f.rule}\t{f.subject}\t{f.name}")


if __name__ == "__main__":
    main()
