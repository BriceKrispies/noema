"""Builds the negative fixture trees of spec/verification/validator-fixtures.md under tools/fixtures/specval/.

Run through `python tools/specval.py --build-fixtures`. The builder writes every fixture tree, its expected.txt and
run.txt, and the manifest of file hashes (manifest.sha256, one `<sha256>  <path>` line per file). The runner
(`python tools/specval.py --fixtures`) never writes: it checks the manifest and compares reports.

Layout of one fixture: <rule>/<fixture>/spec/... (the tree), expected.txt (one `<path>:<line>: <tag>` per seeded
defect) and run.txt (the area codes the runner passes to --area, one run each; `@real` runs the committed tree).
The runner also runs every fixture over the whole tree, where the report must equal expected.txt as well.
"""
from __future__ import annotations

import hashlib
from pathlib import Path

TAGS = {n: f"AC-VER-023.{n}" for n in range(1, 7)}


class Doc:
    def __init__(self):
        self.lines: list[str] = []

    def add(self, *ls):
        self.lines.extend(ls)
        return self

    def next(self) -> int:
        """Line number (1-based) of the next line to be added."""
        return len(self.lines) + 1

    def text(self) -> str:
        return "\n".join(self.lines) + "\n"


class Fx:
    def __init__(self, rule: str, name: str, runs):
        self.rule, self.name, self.runs = rule, name, list(runs)
        self.files: dict[str, Doc] = {}
        self.expected: list[str] = []

    def doc(self, path: str) -> Doc:
        return self.files.setdefault(path, Doc())

    def expect(self, path: str, line: int, rule: int):
        self.expected.append(f"{path}:{line}: {TAGS[rule]}")


# ---------------------------------------------------------------------------------------------
# shared building blocks
# ---------------------------------------------------------------------------------------------

def req_block(d: Doc, area: str, num: int, with_ac: bool = True):
    d.add(f"### REQ-{area}-{num:03d} — Requirement {num}", "",
          f"- **Statement:** The fixture requirement {num} holds.", "- **Priority:** must", "")
    if with_ac:
        ac_block(d, area, num, 1)


def ac_block(d: Doc, area: str, num: int, sub: int, withdrawn: bool = False, level: int = 4, criterion: str = None) -> int:
    d.add("#" * level + f" AC-{area}-{num:03d}.{sub} — Criterion {sub}", "")
    line = d.next() - 2
    if withdrawn:
        d.add(f"Withdrawn: replaced by AC-{area}-{num:03d}.1; superseded by AC-{area}-{num:03d}.1.", "")
    d.add(f"- **Criterion:** {criterion or 'The fixture criterion holds.'}", "- **Verification:** unit",
          "- **Class:** exact", "")
    return line


def inv_block(d: Doc, area: str, num: int) -> int:
    d.add(f"### INV-{area}-{num:03d} — Invariant {num}", "")
    line = d.next() - 2
    d.add("- **Statement:** The fixture invariant holds.", "- **Verification:** unit", "")
    return line


def test_block(d: Doc, area: str, num: int, verifies: str, method: str = "unit") -> int:
    d.add(f"### TEST-{area}-{num:03d} — Test {num}", "")
    line = d.next() - 2
    d.add(f"- **Verifies:** {verifies}", f"- **Method:** {method}", "")
    return line


def cmd_block(d: Doc, ident: str, errors: str = "none", surfaces: str = "UI: none", result: str = "type:LayerId",
              satisfies: str = "REQ-ASE-001", level: int = 3) -> dict:
    d.add("#" * level + f" {ident} — Command", "")
    pos = {"head": d.next() - 2}
    for name, val in (("Satisfies", satisfies), ("Payload", "none"), ("Result", result), ("Errors", errors),
                      ("Undo", "inverse"), ("Surfaces", surfaces)):
        pos[name] = d.next()
        d.add(f"- **{name}:** {val}")
    d.add("")
    return pos


def qry_block(d: Doc, ident: str, errors: str = "none", satisfies: str = "REQ-ASE-001") -> dict:
    d.add(f"### {ident} — Query", "")
    pos = {"head": d.next() - 2}
    for name, val in (("Satisfies", satisfies), ("Parameters", "none"), ("Result", "type:LayerId"), ("Errors", errors)):
        pos[name] = d.next()
        d.add(f"- **{name}:** {val}")
    d.add("")
    return pos


def base_core(fx: Fx):
    """REQ-ASE-001 with AC-ASE-001.1, INV-ASE-001 and the test that names both."""
    d = fx.doc("editor/pixel-editor/base.md")
    d.add("# Base definitions", "")
    req_block(d, "ASE", 1)
    inv_block(d, "ASE", 1)
    t = fx.doc("editor/pixel-editor/tests.md")
    t.add("# Tests", "")
    test_block(t, "ASE", 1, "AC-ASE-001.1, INV-ASE-001")


def base_names(fx: Fx):
    """One defined identifier of every named form: cmd, qry, err, evt, eff, ui, type, term."""
    base_core(fx)
    d = fx.doc("editor/pixel-editor/base.md")
    cmd_block(d, "cmd:layer.create", errors="err:layer.not_found")
    qry_block(d, "qry:layer.list", errors="err:layer.not_found")
    d.add("### type:LayerId — Layer id", "", "- **Owner:** ASE", "", "```rust", "pub struct LayerId(u32);", "```", "")
    d.add("### eff:WriteBlob — Write a blob", "", "The effect writes one blob.", "")
    d.add("### ui:panel.layers — Layers panel", "", "The panel lists the layers.", "")
    d.add("### term:layer-stack — Layer stack", "", "The ordered layers of a sprite.", "")
    d.add("### evt:layer.created — Layer created", "", "Emitted when a layer is created.", "")
    e = fx.doc("editor/pixel-editor/errors.md")
    e.add("# Errors", "", "| Code | Meaning |", "|---|---|", "| `err:layer.not_found` | The layer does not exist. |")


NEIGHBOUR = {
    "REQ": "REQ-ASE-001", "AC": "AC-ASE-001.1", "INV": "INV-ASE-001", "TEST": "TEST-ASE-001",
    "cmd": "cmd:layer.create", "qry": "qry:layer.list", "err": "err:layer.not_found", "evt": "evt:layer.created",
    "eff": "eff:WriteBlob", "ui": "ui:panel.layers", "type": "type:LayerId", "term": "term:layer-stack",
}
FORMS = [("REQ", "REQ-ASE-"), ("AC", "AC-ASE-"), ("INV", "INV-ASE-"), ("TEST", "TEST-ASE-"), ("cmd", "cmd:"),
         ("qry", "qry:"), ("err", "err:"), ("evt", "evt:"), ("eff", "eff:"), ("ui", "ui:"), ("type", "type:"),
         ("term", "term:")]


# ---------------------------------------------------------------------------------------------
# a mini implementation plan (rule 5 and the Requirements-field fixture of rule 1)
# ---------------------------------------------------------------------------------------------

def plan(fx: Fx, wps=None, gates=None, counts=None, total=4) -> dict:
    """Four requirements REQ-ASE-001..004 (each with one criterion and one test), three work packages and two
    gate rows. Returns the line numbers of the interesting lines."""
    import re
    pos = {}
    r = fx.doc("editor/pixel-editor/plan-reqs.md")
    r.add("# Plan requirements", "")
    t = fx.doc("editor/pixel-editor/plan-tests.md")
    t.add("# Plan tests", "")
    for n in range(1, 5):
        pos[("req", n)] = r.next()
        req_block(r, "ASE", n)
        test_block(t, "ASE", n, f"AC-ASE-{n:03d}.1")
    wps = wps or [
        dict(id="WP-01", name="Alpha", reqs=[1, 2], deps="none", tests=[1, 2]),
        dict(id="WP-02", name="Beta", reqs=[3], deps="WP-01", tests=[3]),
        dict(id="WP-03", name="Gamma", reqs=[4], deps="WP-02", tests=[4]),
    ]
    gates = gates or [("G0 Alpha", ["WP-01", "WP-02"]), ("G1 Beta", ["WP-03"])]
    w = fx.doc("implementation/work-packages.md")
    w.add("# Work packages", "")
    fields = {}
    for p in wps:
        pos[(p["id"], "head")] = w.next()
        w.add(f"### {p['id']} — {p['name']}", "", "- **Scope:** The fixture package.")
        req_text = ", ".join([f"REQ-ASE-{n:03d}" for n in p["reqs"]] + p.get("req_extra", []))
        gate_text = ", ".join(x if isinstance(x, str) else f"TEST-ASE-{x:03d}" for x in p["tests"])
        pos[(p["id"], "Requirements")] = w.next()
        w.add(f"- **Requirements:** {req_text}")
        pos[(p["id"], "Depends on")] = w.next()
        w.add(f"- **Depends on:** {p['deps']}")
        pos[(p["id"], "Completion gate")] = w.next()
        w.add(f"- **Completion gate:** {gate_text}", "")
        fields[p["id"]] = (len(set(re.findall(r"REQ-ASE-\d{3}", req_text))), len(set(re.findall(r"TEST-ASE-\d{3}", gate_text))))
    g = fx.doc("implementation/dependency-graph.md")
    g.add("# Dependency graph", "", "## 5. Work package table", "",
          "| WP | Name | Layer | Requirements | Depends on (packages) | Noema tasks | Gate tests |",
          "|---|---|---|---|---|---|---|")
    for p in wps:
        nreq, ntest = fields[p["id"]]
        if counts and p["id"] in counts:
            nreq, ntest = counts[p["id"]]
        pos[(p["id"], "count")] = g.next()
        g.add(f"| {p['id']} | {p['name']} | L0 | {nreq} | {p['deps']} | none | {ntest} |")
    g.add("", f"Requirement total: {total} (the requirements of the fixture).", "", "## 10. Completion gates", "",
          "| Gate | Packages | Condition |", "|---|---|---|")
    for n, (label, pk) in enumerate(gates):
        pos[("row", n)] = g.next()
        g.add(f"| {label} | {', '.join(pk)} | The fixture gate. |")
    g.add("")
    return pos


# ---------------------------------------------------------------------------------------------
# fixture sets
# ---------------------------------------------------------------------------------------------

def rule1() -> list[Fx]:
    out = []
    # heading position: twelve forms, heading levels 3 and 4 alternately
    for idx, (form, stem) in enumerate(FORMS):
        fx = Fx("r1", f"heading-{form}", ["ASE"])
        base_names(fx)
        d = fx.doc("editor/pixel-editor/seed.md")
        d.add("# Seeded fixture", "")
        level = 3 if idx % 2 == 0 else 4
        fx.expect("editor/pixel-editor/seed.md", d.next(), 1)
        d.add("#" * level + f" `{stem}` — Fragment heading", "",
              f"The neighbouring line names `{NEIGHBOUR[form]}` completely.")
        out.append(fx)
    # field-value position
    specs = {
        "AC": ("test", "Verifies", "AC-ASE-001.1, `AC-ASE-`"),
        "INV": ("test", "Verifies", "INV-ASE-001, `INV-ASE-`"),
        "TEST": ("reqnote", "Verifies", "`TEST-ASE-`"),
        "cmd": ("qry", "Satisfies", "REQ-ASE-001, `cmd:`"),
        "qry": ("cmd", "Surfaces", "UI: none, `qry:`"),
        "err": ("cmd", "Errors", "err:layer.not_found, `err:`"),
        "evt": ("cmd", "Errors", "err:layer.not_found, `evt:`"),
        "eff": ("cmd", "Surfaces", "UI: none, `eff:`"),
        "ui": ("cmd", "Surfaces", "UI: none, `ui:`"),
        "type": ("cmd", "Result", "type:LayerId, `type:`"),
        "term": ("cmd", "Surfaces", "UI: none, `term:`"),
    }
    for form, stem in FORMS:
        fx = Fx("r1", f"field-{form}", ["IMPL"] if form == "REQ" else ["ASE"])
        if form == "REQ":
            pos = plan(fx, wps=[
                dict(id="WP-01", name="Alpha", reqs=[1, 2], deps="none", tests=[1, 2], req_extra=["`REQ-ASE-`"]),
                dict(id="WP-02", name="Beta", reqs=[3], deps="WP-01", tests=[3]),
                dict(id="WP-03", name="Gamma", reqs=[4], deps="WP-02", tests=[4]),
            ])
            fx.expect("implementation/work-packages.md", pos[("WP-01", "Requirements")], 1)
            out.append(fx)
            continue
        base_names(fx)
        d = fx.doc("editor/pixel-editor/seed.md")
        d.add("# Seeded fixture", "")
        host, field, value = specs[form]
        if host == "test":
            d.add("### TEST-ASE-002 — Seeded test", "")
            fx.expect("editor/pixel-editor/seed.md", d.next(), 1)
            d.add(f"- **Verifies:** {value}", "- **Method:** unit", "")
        elif host == "reqnote":
            d.add("### REQ-ASE-002 — Seeded requirement note", "", "- **Statement:** The seeded requirement holds.",
                  "- **Priority:** must")
            fx.expect("editor/pixel-editor/seed.md", d.next(), 1)
            d.add(f"- **Verifies:** {value}", "")
            ac_block(d, "ASE", 2, 1)
            test_block(d, "ASE", 2, "AC-ASE-002.1")
        elif host == "qry":
            pos = qry_block(d, "qry:layer.peek")
            lines = d.lines
            lines[pos[field] - 1] = f"- **{field}:** {value}"
            fx.expect("editor/pixel-editor/seed.md", pos[field], 1)
        else:
            pos = cmd_block(d, "cmd:layer.delete", errors="err:layer.not_found")
            d.lines[pos[field] - 1] = f"- **{field}:** {value}"
            fx.expect("editor/pixel-editor/seed.md", pos[field], 1)
        d.add(f"The neighbouring line names `{NEIGHBOUR[form]}` completely.")
        out.append(fx)
    return out


def rule2() -> list[Fx]:
    out = []
    # the type name Pattern defined in two areas
    fx = Fx("r2", "pattern-two-areas", ["ART", "ASE"])
    for path in ("editor/pixel-editor/patterns.md", "rendering/art-direction/patterns.md"):
        d = fx.doc(path)
        d.add("# Patterns", "")
        if path.startswith("rendering"):
            fx.expect(path, d.next(), 2)
        d.add("### type:Pattern — A pattern", "", "- **Owner:** ART", "", "```rust", "pub struct Pattern(u32);", "```", "")
    out.append(fx)
    # a requirement of RAS defined in a file of geometry/
    fx = Fx("r2", "requirement-in-foreign-area", ["GEO", "RAS"])
    d = fx.doc("geometry/foreign.md")
    d.add("# Foreign", "")
    fx.expect("geometry/foreign.md", d.next(), 2)
    req_block(d, "RAS", 1, with_ac=False)
    d = fx.doc("raster/criteria.md")
    d.add("# Criteria", "")
    ac_block(d, "RAS", 1, 1, level=3)
    d = fx.doc("raster/tests.md")
    d.add("# Tests", "")
    test_block(d, "RAS", 1, "AC-RAS-001.1")
    out.append(fx)
    # the same criterion heading in two files of physics/
    fx = Fx("r2", "heading-twice-same-area", ["PHY"])
    d = fx.doc("physics/a.md")
    d.add("# First", "")
    req_block(d, "PHY", 1)
    d = fx.doc("physics/b.md")
    d.add("# Second", "")
    fx.expect("physics/b.md", d.next(), 2)
    ac_block(d, "PHY", 1, 1, level=3)
    d = fx.doc("physics/tests.md")
    d.add("# Tests", "")
    test_block(d, "PHY", 1, "AC-PHY-001.1")
    out.append(fx)
    # a term defined by a table row and by a heading in animation/
    fx = Fx("r2", "term-row-and-heading", ["ANI"])
    d = fx.doc("animation/terms-a.md")
    d.add("# Terms A", "", "| Term | Meaning |", "|---|---|", "| `term:clip-length` | The duration of a clip. |")
    d = fx.doc("animation/terms-b.md")
    d.add("# Terms B", "")
    fx.expect("animation/terms-b.md", d.next(), 2)
    d.add("### term:clip-length — Clip length", "", "The duration of a clip.")
    out.append(fx)
    # the committed tree
    out.append(Fx("r2", "whole-tree-clean", ["@real"]))
    return out


AREA_DIRS = [("ARCH", "architecture"), ("DATA", "data-model"), ("RAS", "raster"), ("GEO", "geometry"),
             ("RIG", "rigging"), ("PHY", "physics"), ("ANI", "animation"), ("ENV", "environments"),
             ("EXP", "export"), ("PER", "persistence")]


def rule3() -> list[Fx]:
    out = []
    for code, directory in AREA_DIRS:
        for kind in ("ac", "inv"):
            fx = Fx("r3", f"{code.lower()}-{kind}", [code])
            d = fx.doc(f"{directory}/main.md")
            d.add("# Main", "")
            req_block(d, code, 1, with_ac=False)
            if kind == "ac":
                fx.expect(f"{directory}/main.md", d.next(), 3)
                ac_block(d, code, 1, 1)
                ac_block(d, code, 1, 2)
                ac_block(d, code, 1, 3, withdrawn=True)
                named = f"AC-{code}-001.2"
            else:
                ac_block(d, code, 1, 1)
                ac_block(d, code, 1, 2, withdrawn=True)
                fx.expect(f"{directory}/main.md", d.next(), 3)
                inv_block(d, code, 1)
                named = f"AC-{code}-001.1"
            t = fx.doc(f"{directory}/tests.md")
            t.add("# Tests", "")
            test_block(t, code, 1, named)
            out.append(fx)
    fx = Fx("r3", "test-in-other-area", ["RAS"])
    d = fx.doc("raster/main.md")
    d.add("# Main", "")
    req_block(d, "RAS", 1)
    t = fx.doc("verification/tests.md")
    t.add("# Tests", "")
    test_block(t, "VER", 1, "AC-RAS-001.1")
    out.append(fx)
    return out


NAMESPACES = ["layer", "frame", "cel", "tag", "slice", "palette", "brush", "mask", "tool", "sheet"]


def rule4() -> list[Fx]:
    out = []
    for n, ns in enumerate(NAMESPACES, 1):
        fx = Fx("r4", f"dangling-c{n:02d}", ["ASE"])
        base_core(fx)
        d = fx.doc(f"editor/pixel-editor/{ns}.md")
        d.add(f"# The {ns} commands", "")
        pos = cmd_block(d, f"cmd:{ns}.create", errors=f"err:{ns}.not_found, err:{ns}.missing", result="none")
        fx.expect(f"editor/pixel-editor/{ns}.md", pos["Errors"], 4)
        e = fx.doc("editor/pixel-editor/errors.md")
        e.add("# Errors", "", "| Code | Meaning |", "|---|---|", f"| `err:{ns}.not_found` | The {ns} does not exist. |")
        out.append(fx)
    for n, ns in enumerate(NAMESPACES, 1):
        fx = Fx("r4", f"orphan-n{n:02d}", ["ASE"])
        base_core(fx)
        d = fx.doc(f"editor/pixel-editor/{ns}.md")
        d.add(f"# The {ns} commands", "")
        cmd_block(d, f"cmd:{ns}.create", errors=f"err:{ns}.not_found", result="none")
        e = fx.doc("editor/pixel-editor/errors.md")
        e.add("# Errors", "", "| Code | Meaning |", "|---|---|", f"| `err:{ns}.not_found` | The {ns} does not exist. |")
        fx.expect("editor/pixel-editor/errors.md", e.next(), 4)
        e.add(f"| `err:{ns}.unused` | No command returns this code. |")
        out.append(fx)
    # a code defined in a catalogue of another area and named by an Errors field of this area
    fx = Fx("r4", "code-from-other-area-resolves", ["ASE"])
    base_core(fx)
    d = fx.doc("editor/pixel-editor/layer.md")
    d.add("# Layer commands", "")
    cmd_block(d, "cmd:layer.create", errors="err:raster.out_of_range", result="none")
    e = fx.doc("raster/errors.md")
    e.add("# Errors", "", "| Code | Meaning |", "|---|---|", "| `err:raster.out_of_range` | The coordinate is outside the image. |")
    out.append(fx)
    # a code named only by an acceptance criterion
    fx = Fx("r4", "code-named-only-by-criterion", ["ASE"])
    d = fx.doc("editor/pixel-editor/base.md")
    d.add("# Base definitions", "")
    req_block(d, "ASE", 1, with_ac=False)
    ac_block(d, "ASE", 1, 1, criterion="The command returns err:layer.unused for a missing layer.")
    t = fx.doc("editor/pixel-editor/tests.md")
    t.add("# Tests", "")
    test_block(t, "ASE", 1, "AC-ASE-001.1")
    e = fx.doc("editor/pixel-editor/errors.md")
    e.add("# Errors", "", "| Code | Meaning |", "|---|---|", "| `err:layer.unused` | The layer is missing. |")
    out.append(fx)
    # a code named only by a test Method
    fx = Fx("r4", "code-named-only-by-test-method", ["ASE"])
    base_core(fx)
    t = fx.doc("editor/pixel-editor/tests.md")
    test_block(t, "ASE", 2, "AC-ASE-001.1", method="unit, checks err:layer.unused")
    e = fx.doc("editor/pixel-editor/errors.md")
    e.add("# Errors", "", "| Code | Meaning |", "|---|---|", "| `err:layer.unused` | The layer is missing. |")
    out.append(fx)
    return out


def rule5() -> list[Fx]:
    out = []
    P = lambda i, n: dict(id=f"WP-0{i}", name=n)  # noqa: E731

    fx = Fx("r5", "requirement-unowned-or-doubled", ["IMPL"])
    pos = plan(fx, wps=[
        dict(P(1, "Alpha"), reqs=[1, 2], deps="none", tests=[1, 2]),
        dict(P(2, "Beta"), reqs=[3], deps="WP-01", tests=[3]),
        dict(P(3, "Gamma"), reqs=[3], deps="WP-02", tests=[3, 4]),
    ])
    fx.expect("implementation/work-packages.md", pos[("WP-03", "head")], 5)
    fx.expect("editor/pixel-editor/plan-reqs.md", pos[("req", 4)], 5)
    out.append(fx)

    fx = Fx("r5", "requirement-outside-set", ["IMPL"])
    pos = plan(fx, wps=[
        dict(P(1, "Alpha"), reqs=[1, 2], deps="none", tests=[1, 2]),
        dict(P(2, "Beta"), reqs=[3], deps="WP-01", tests=[3]),
        dict(P(3, "Gamma"), reqs=[4], deps="WP-02", tests=[4], req_extra=["REQ-ASE-009"]),
    ])
    fx.expect("implementation/work-packages.md", pos[("WP-03", "Requirements")], 5)
    out.append(fx)

    fx = Fx("r5", "gate-test-undefined", ["IMPL"])
    pos = plan(fx, wps=[
        dict(P(1, "Alpha"), reqs=[1, 2], deps="none", tests=[1, 2]),
        dict(P(2, "Beta"), reqs=[3], deps="WP-01", tests=[3]),
        dict(P(3, "Gamma"), reqs=[4], deps="WP-02", tests=[4, "TEST-ASE-099"]),
    ])
    fx.expect("implementation/work-packages.md", pos[("WP-03", "Completion gate")], 5)
    out.append(fx)

    fx = Fx("r5", "verifying-test-not-in-gate", ["IMPL"])
    pos = plan(fx, wps=[
        dict(P(1, "Alpha"), reqs=[1, 2], deps="none", tests=[1, 2]),
        dict(P(2, "Beta"), reqs=[3], deps="WP-01", tests=[3]),
        dict(P(3, "Gamma"), reqs=[4], deps="WP-02", tests=[3]),
    ])
    fx.expect("implementation/work-packages.md", pos[("WP-03", "Completion gate")], 5)
    out.append(fx)

    fx = Fx("r5", "package-in-two-gate-rows", ["IMPL"])
    pos = plan(fx, gates=[("G0 Alpha", ["WP-01", "WP-02"]), ("G1 Beta", ["WP-02"])])
    fx.expect("implementation/dependency-graph.md", pos[("row", 0)], 5)
    fx.expect("implementation/dependency-graph.md", pos[("row", 1)], 5)
    fx.expect("implementation/work-packages.md", pos[("WP-03", "head")], 5)
    out.append(fx)

    fx = Fx("r5", "dependency-in-later-gate", ["IMPL"])
    pos = plan(fx, wps=[
        dict(P(1, "Alpha"), reqs=[1, 2], deps="WP-03", tests=[1, 2]),
        dict(P(2, "Beta"), reqs=[3], deps="none", tests=[3]),
        dict(P(3, "Gamma"), reqs=[4], deps="none", tests=[4]),
    ])
    fx.expect("implementation/work-packages.md", pos[("WP-01", "Depends on")], 5)
    out.append(fx)

    fx = Fx("r5", "dependency-cycle", ["IMPL"])
    pos = plan(fx, wps=[
        dict(P(1, "Alpha"), reqs=[1, 2], deps="WP-02", tests=[1, 2]),
        dict(P(2, "Beta"), reqs=[3], deps="WP-01", tests=[3]),
        dict(P(3, "Gamma"), reqs=[4], deps="none", tests=[4]),
    ])
    fx.expect("implementation/work-packages.md", pos[("WP-01", "Depends on")], 5)
    out.append(fx)

    fx = Fx("r5", "counts-differ", ["IMPL"])
    pos = plan(fx, counts={"WP-01": (3, 2)})
    fx.expect("implementation/dependency-graph.md", pos[("WP-01", "count")], 5)
    out.append(fx)
    return out


# ---------------------------------------------------------------------------------------------


# ---------------------------------------------------------------------------------------------
# rule 6: the anti-tautology and harness rules of the formal criteria (AC-VER-023.6, tools/criterion_rules.py)
# ---------------------------------------------------------------------------------------------

def vocab(fx: Fx):
    """A small harness vocabulary, so that every name a seeded criterion uses is defined except the seeded one."""
    d = fx.doc("verification/criterion-harness.md")
    d.add("# Harness vocabulary", "", "The fixture `fixture.sprite` has its record FIX-SPRITE.", "",
          "```noema fx.base",
          "def fx.blank :: int -> fixture_sprite.",
          "fx.blank(N) := FixtureSprite(N).",
          "",
          "def fx.effects :: result(int, str) -> array(int).",
          "fx.effects(R) := [].",
          "",
          "def fx.stroke_input :: fixture_sprite -> int -> int.",
          "fx.stroke_input(F, N) := N.",
          "",
          "def obs.count :: fixture_sprite -> int.",
          "obs.count(F) := 0.",
          "",
          "def fixture.sprite :: sprite_size -> fixture_sprite.",
          "fixture.sprite(Size) := fx.blank(0).",
          "```", "")


def seeded_criterion(fx: Fx, formal: list[str], criterion: str = None, before: list[str] = ()) -> int:
    """REQ-ASE-002 with AC-ASE-002.1 carrying `formal`; returns the line of the criterion heading."""
    base_names(fx)
    vocab(fx)
    d = fx.doc("editor/pixel-editor/seed.md")
    d.add("# Seeded fixture", "", *before)
    d.add("### REQ-ASE-002 — Seeded requirement", "", "- **Statement:** The seeded requirement holds.", "- **Priority:** must", "")
    line = ac_block(d, "ASE", 2, 1, criterion=criterion)
    d.add("```formal", *formal, "```", "")
    test_block(d, "ASE", 2, "AC-ASE-002.1")
    return line


def rule6() -> list[Fx]:
    out = []
    P = "editor/pixel-editor/seed.md"

    def crit(name, formal, criterion=None, before=()):
        fx = Fx("r6", name, ["ASE"])
        fx.expect(P, seeded_criterion(fx, formal, criterion, before), 6)
        out.append(fx)

    crit("harness-generator", ["statement := all(C, stroke_case, holds(obs.count(C) == 1)).",
                               "evidence := sampled(gen.StrokeCase, 10)."])
    crit("harness-fixture-argument", ["statement := holds((F is fixture.sprite(SpriteSize(4, 4)), draw.bounds_after(F) == 3)).",
                                      "evidence := concrete."])
    crit("harness-vocabulary-undefined", ["statement := holds((F is fixture.sprite(SpriteSize(4, 4)), obs.changed(F) == 3)).",
                                          "evidence := concrete."])
    crit("guard-in-claim", ["statement := all(N, range(int, 0, 3), holds(layer.too_deep(N)) => holds(cmd:layer.nest(N) == Err(\"layer.not_found\"))).",
                            "evidence := exhaustive."],
         before=["### cmd:layer.nest — Nest a layer", "",
                 "- **Satisfies:** REQ-ASE-001", "- **Gating:** REQ-ASE-001", "- **Effects:** none", "- **Limits:** none",
                 "- **Payload:** none", "- **Result:** type:LayerId",
                 "- **Errors:** err:layer.not_found", "- **Undo:** inverse", "- **Surfaces:** UI: none", "",
                 "**Decision table.**", "",
                 "| # | When | Outcome | Ref |", "|---|---|---|---|",
                 "| 1 | `layer.too_deep(State)` | `err:layer.not_found` | REQ-ASE-001 |",
                 "| 2 | `true` | `ok(State, 0, [])` | REQ-ASE-001 |", ""])
    crit("no-anchor", ["statement := all(X, range(int, 0, 9), holds(obs.count(fx.blank(X)) == obs.count(fx.blank(X + 1)))).",
                       "evidence := exhaustive."])
    crit("table-path-observation", ["statement := holds(fx.effects(cmd:layer.create(1)) == []).",
                                    "evidence := concrete."])
    crit("fixed-fixture-size", ["statement := all(X, range(int, 0, 9), holds((F is fixture.sprite(SpriteSize(4, 4)), obs.count(F) == 0))).",
                                "evidence := exhaustive."])
    crit("input-narrower-than-text", ["statement := all(X, range(int, 0, 9), holds((F is fixture.sprite(SpriteSize(X, X)), fx.stroke_input(F, X) == 2))).",
                                      "evidence := exhaustive."],
         criterion="A stroke with any pen pressure draws the same cells.")

    def fixture_def(name, lines, at):
        fx = Fx("r6", name, ["ASE"])
        base_names(fx)
        vocab(fx)
        d = fx.doc("editor/pixel-editor/seed.md")
        d.add("# Seeded fixture", "", *lines[0], "```noema fixture.seeded")
        fx.expect(P, d.next() + at, 6)
        d.add(*lines[1], "```", "")
        out.append(fx)

    fixture_def("fixture-internal-call", (["The fixture has its record FIX-PAINTED.", ""],
                                          ["def fixture.painted :: sprite_size -> fixture_sprite.",
                                           "fixture.painted(Size) := draw.paint(fixture.sprite(Size))."]), 0)
    fixture_def("fixture-not-a-state", (["The fixture has its record FIX-COLOUR.", ""],
                                        ["def fixture.colour :: int -> pixel_value.",
                                         "fixture.colour(N) := Gray(Gray8(N, 255))."]), 0)
    fixture_def("fixture-no-record", ([],
                                      ["def fixture.blank_sprite :: sprite_size -> fixture_sprite.",
                                       "fixture.blank_sprite(Size) := fixture.sprite(Size)."]), 0)
    fixture_def("subject-takes-fixture", ([],
                                          ["def draw.bounds_after :: fixture_sprite -> int.",
                                           "draw.bounds_after(F) := 0."]), 0)
    return out

def build(base: Path):
    fixtures = rule1() + rule2() + rule3() + rule4() + rule5() + rule6()
    for fx in fixtures:
        root = base / fx.rule / fx.name
        root.mkdir(parents=True, exist_ok=True)
        for path, doc in fx.files.items():
            target = root / "spec" / path
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(doc.text().encode("utf-8"))
        (root / "expected.txt").write_bytes(("".join(f"{e}\n" for e in sorted(fx.expected))).encode("utf-8"))
        (root / "run.txt").write_bytes(("".join(f"{r}\n" for r in fx.runs)).encode("utf-8"))
    lines = []
    for p in sorted(base.rglob("*")):
        if p.is_file() and p.name != "manifest.sha256":
            lines.append(f"{hashlib.sha256(p.read_bytes()).hexdigest()}  {p.relative_to(base).as_posix()}")
    (base / "manifest.sha256").write_bytes(("\n".join(lines) + "\n").encode("utf-8"))
    print(f"wrote {len(fixtures)} fixtures and a manifest of {len(lines)} files under {base}")
