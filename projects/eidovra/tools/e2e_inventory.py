"""The end-to-end capability inventory and the scenario coverage check (spec/verification/e2e.md).

The inventory is generated from the specification, never written by hand, and holds one row per capability.  The
coverage check reads the scenario files of tools/eidovra-e2e/scenarios and decides, per capability, whether exactly one
scenario is its primary scenario.  `tools/specval.py` calls both; `tools/eidovra-e2e/e2e.py` imports them.

    python -I tools/e2e_inventory.py                 print the inventory (id, source, title) and the coverage numbers
    python -I tools/e2e_inventory.py --json OUT      also write the inventory as JSON
"""
from __future__ import annotations

import re
import sys
from pathlib import Path

ROOT = Path(__file__).resolve().parent.parent
SCENARIOS = ROOT / "tools" / "eidovra-e2e" / "scenarios"

# Brief sections whose product requirements are capabilities (e2e.md section 2.2).  Section 8 (pixel editor parity) is the
# parity rows; sections 1 to 4 and 18 to 24 are architecture, process, performance and verification obligations that no
# person's input shows.
PRD_SECTIONS = {5, 6, 7, 9, 10, 11, 12, 13, 14, 15, 16, 17}
# A product requirement whose every criterion is verified by one of these methods shows nothing a person drives.
NOT_DRIVEN = {"inspection", "static-analysis", "perf-regression", "fuzz", "property", "exhaustive", "numerical"}
PARITY_PARTS = ("part-a", "part-b", "part-c", "part-d")
# frontend files that define `ui:` elements but are not one panel or workspace of their own
SURFACE_DIRS = (("frontend/panels/", "panel"), ("frontend/workspaces/", "workspace"))
# a controller flips the coverage check from a tracked count to errors by setting this to "error" (e2e.md section 7.3)
COVERAGE_MODE = "tracked"

# Journey variants (e2e.md section 2.3): slug, title, the specification file that defines the path
JOURNEYS = (
    ("native-project-save", "Native project: new, save, close, open, edit, save", "persistence/project-operations.md"),
    ("native-project-save-as", "Native project saved under a second name", "persistence/project-operations.md"),
    ("single-document-file", "One document as a single file", "persistence/import-export.md"),
    ("pixel-editor-file", ".pixel-editor write and read", "editor/pixel-editor/formats/ase-chunks.md"),
    ("png-flat", "PNG export of the flattened sprite and import", "editor/pixel-editor/formats/png-gif.md"),
    ("gif-animation", "GIF animation export and import", "editor/pixel-editor/formats/png-gif.md"),
    ("modern-formats", "The formats of modern-formats.md", "editor/pixel-editor/formats/modern-formats.md"),
    ("other-formats", "The formats of other-formats.md", "editor/pixel-editor/formats/other-formats.md"),
    ("sprite-sheet", "Sprite sheet export and import", "editor/pixel-editor/sheets/index.md"),
    ("runtime-package", "Runtime package compile and read-back", "export/compile-pipeline.md"),
    ("atlas-export", "Atlas export", "export/atlas-sheet.md"),
    ("autosave-recovery", "Autosave, forced close, relaunch, recovery", "persistence/autosave-recovery.md"),
    ("linked-external-asset", "Linked external file changed on disk, relaunch", "persistence/external-changes.md"),
)
# files of editor/pixel-editor/formats that are not a format of their own
FORMAT_FILES_NOT_FORMATS = {"_interfaces.md", "index.md", "types.md", "ase-chunks-requirements.md"}
JOURNEY_FORMAT_FILES = {"ase-chunks.md", "png-gif.md", "modern-formats.md", "other-formats.md"}

CAP_RE = re.compile(r"^cap:[a-z][a-z0-9-]*(\.[a-z0-9][a-z0-9-]*)+$")


def slug(text: str, limit: int = 56) -> str:
    s = re.sub(r"`", "", text)
    s = re.sub(r"[^a-z0-9]+", "-", s.lower()).strip("-")
    return s[:limit].rstrip("-") or "row"


def _table_rows(lines: list[str]):
    """[(line number, cells)] of the rows of every pipe table, with the header cells of the table each row is in."""
    out, header = [], None
    for n, ln in enumerate(lines, 1):
        t = ln.strip()
        if not t.startswith("|"):
            header = None
            continue
        cells = [c.strip() for c in t.strip("|").split("|")]
        if all(re.fullmatch(r":?-{3,}:?", c) for c in cells):
            continue
        if header is None:
            header = cells
            continue
        out.append((n, header, cells))
    return out


def inventory(defs, spec: Path) -> list[dict]:
    """The capabilities, in id order: {id, source, title, path, line}."""
    rows: list[dict] = []
    seen: set[str] = set()

    def add(cid, source, title, path, line):
        base, k = cid, 2
        while cid in seen:
            cid = f"{base}-{k}"
            k += 1
        seen.add(cid)
        rows.append({"id": cid, "source": source, "title": title, "path": path, "line": line})

    # 1. pixel editor parity: one capability per feature row of the four matrix parts; the two session and preference
    #    tables of part D and each parity-gap file are one capability each (they are lists of settings and gaps).
    for part in PARITY_PARTS:
        f = spec / "editor" / "pixel-editor" / "parity" / f"{part}.md"
        if not f.exists():
            continue
        for n, head, cells in _table_rows(f.read_text(encoding="utf-8").splitlines()):
            if head[:1] == ["Feature"] and "Status" in head and len(cells) == len(head):
                add(f"cap:ase.{part}.{slug(cells[0])}", "parity-row", re.sub(r"`", "", cells[0]), f"editor/pixel-editor/parity/{part}.md", n)
            elif head[:2] == ["Row", "Feature"] and "Status" in head and len(cells) == len(head):
                add(f"cap:ase.{part}.{slug(cells[1])}", "parity-row", re.sub(r"`", "", cells[1]), f"editor/pixel-editor/parity/{part}.md", n)
    for stem, title in (("part-d-preferences", "Preferences"), ("part-d-session", "Session state")):
        if (spec / "editor" / "pixel-editor" / "parity" / f"{stem}.md").exists():
            add(f"cap:ase.{stem}", "parity-file", title, f"editor/pixel-editor/parity/{stem}.md", 1)
    gaps = spec / "editor" / "pixel-editor" / "parity-gaps"
    if gaps.exists():
        for f in sorted(gaps.glob("*.md")):
            if f.name != "index.md":
                add(f"cap:ase.gap.{slug(f.stem)}", "parity-gap-file", f.stem.replace("-", " "), f"editor/pixel-editor/parity-gaps/{f.name}", 1)

    # 2. Product requirements of the brief sections in PRD_SECTIONS that some criterion shows by a driven method
    prod = spec / "requirements" / "product.md"
    if prod.exists():
        want: set[str] = set()
        for _, head, cells in _table_rows(prod.read_text(encoding="utf-8").splitlines()):
            m = re.match(r"(\d+)\s", cells[0]) if head[:1] == ["Brief section"] else None
            if m and int(m.group(1)) in PRD_SECTIONS:
                want.update(re.findall(r"REQ-PRD-\d{3}", cells[1]))
        for req in sorted(want):
            if req not in defs:
                continue
            acs = [k for k in defs if k.startswith("AC-PRD-" + req[-3:] + ".")]
            methods = {defs[a][0].fields.get("Verification", "").strip().strip("`").split()[:1][0].rstrip(".,;").lower()
                       for a in acs if defs[a][0].fields.get("Verification", "").strip()}
            if methods and methods <= NOT_DRIVEN:
                continue
            d = defs[req][0]
            add(f"cap:prd.{req[-3:]}", "product-requirement", d.title, d.path, d.line)

    # 3. Panels and workspaces: every file under frontend/panels and frontend/workspaces that defines a ui: element
    ui_files: dict[str, int] = {}
    for k, ds in defs.items():
        if k.startswith("ui:"):
            ui_files.setdefault(ds[0].path, ds[0].line)
    for prefix, kind in SURFACE_DIRS:
        for path in sorted(p for p in ui_files if p.startswith(prefix)):
            stem = Path(path).stem
            add(f"cap:ui.{kind}.{slug(stem)}", f"{kind}-file", stem.replace("-", " "), path, 1)
    # 4. Journey variants (section 2.3)
    for slug_, title, path in JOURNEYS:
        add(f"cap:journey.{slug_}", "journey-variant", title, path, 1)
    fdir = spec / "editor" / "pixel-editor" / "formats"
    if fdir.is_dir():
        for f in sorted(fdir.glob("*.md")):
            if f.name not in FORMAT_FILES_NOT_FORMATS and f.name not in JOURNEY_FORMAT_FILES:
                add(f"cap:journey.format-{slug(f.stem)}", "journey-variant", f"Format file {f.name} has no journey row", f"editor/pixel-editor/formats/{f.name}", 1)
    rows.sort(key=lambda r: r["id"])
    return rows


# ------------------------------------------------------------------------------------------------ scenarios

def load_scenarios(root: Path = SCENARIOS) -> tuple[list[dict], list[str]]:
    """[(scenario dict with `_path`)] of every *.yaml under root, and the problems found reading them."""
    import yaml
    out, problems = [], []
    if not root.exists():
        return out, problems
    for f in sorted(root.rglob("*.yaml")):
        rel = f.relative_to(ROOT).as_posix() if f.is_relative_to(ROOT) else str(f)
        try:
            d = yaml.safe_load(f.read_text(encoding="utf-8"))
        except Exception as e:  # noqa: BLE001
            problems.append(f"{rel}: not YAML: {e}")
            continue
        if not isinstance(d, dict):
            problems.append(f"{rel}: not a mapping")
            continue
        d["_path"] = rel
        out.append(d)
    return out, problems


CHECK_KINDS = {"canvas", "canvas-size", "replay", "view", "file", "screenshot", "query", "human"}
# kinds that never prove a capability: a review is not a pass, a golden never stands alone, a replay shows determinism only
NO_PROOF_KINDS = {"human", "screenshot", "replay"}
# `empty` is a negative result (Undo, a new sprite): e2e.md section 4.2 lets it stand only with a mutant the runner checks
_POSITIVE = {"pixel", "set", "exactly", "connected", "empty"}


def _has_positive(asserts) -> bool:
    """True when some assert item fails on an empty canvas (blank, within and a zero minimum count do not)."""
    for item in asserts if isinstance(asserts, list) else []:
        if not isinstance(item, dict):
            continue
        for k, v in item.items():
            if k in _POSITIVE or (k == "colours" and v) or (k == "count" and isinstance(v, dict) and (v.get("min") or 0) >= 1):
                return True
    return False


def scenario_problems(sc: dict, caps: set[str]) -> list[str]:
    """The format rules of e2e.md section 3 that need no app: what a scenario file must say."""
    p, who = [], sc["_path"]
    journey = sc.get("kind") == "journey"
    for key in (("id", "title", "primary", "phases") if journey else ("id", "title", "primary", "intent", "checks")):
        if key not in sc:
            p.append(f"{who}: missing field {key}")
    if p:
        return p
    if journey:
        return journey_problems(sc, caps)
    if sc["id"] != Path(who).stem:
        p.append(f"{who}: id {sc['id']} is not the file name")
    lines = [ln for ln in str(sc["intent"]).splitlines() if ln.strip() and not ln.strip().startswith("#")]
    if len(lines) > 200:
        p.append(f"{who}: intent has {len(lines)} lines (at most 200)")
    prim = sc["primary"] if isinstance(sc["primary"], list) else []
    if not prim or len(prim) > 6:
        p.append(f"{who}: primary lists {len(prim)} capabilities (1 to 6)")
    for c in prim + list(sc.get("also") or []):
        if c not in caps:
            p.append(f"{who}: {c} is not a capability of the inventory")
    proved: set[str] = set()
    ids = set()
    for ch in sc["checks"] if isinstance(sc["checks"], list) else []:
        if not isinstance(ch, dict) or "kind" not in ch or "id" not in ch:
            p.append(f"{who}: a check without id and kind")
            continue
        if ch["id"] in ids:
            p.append(f"{who}: check id {ch['id']} is used twice")
        ids.add(ch["id"])
        if ch["kind"] == "transcript-echo":
            p.append(f"{who}: check {ch['id']}: kind {ch['kind']} reads the script's own input and proves nothing")
        elif ch["kind"] not in CHECK_KINDS:
            p.append(f"{who}: check {ch['id']}: unknown kind {ch['kind']}")
        if not ch.get("proves") or not str(ch.get("because") or "").strip():
            p.append(f"{who}: check {ch['id']} lacks proves or because")
        if ch["kind"] == "canvas" and not _has_positive(ch.get("assert")):
            p.append(f"{who}: check {ch['id']}: canvas assertions hold on an empty canvas (add a pixel, set, exactly, connected, count with min >= 1 or colours)")
        if ch["kind"] not in NO_PROOF_KINDS:
            proved.update(ch.get("proves") or [])
    for c in prim:
        if c not in proved:
            p.append(f"{who}: primary {c} is proved by no check")
    for c in proved - set(prim) - set(sc.get("also") or []):
        p.append(f"{who}: a check proves {c}, which is neither primary nor also")
    named = set()
    for ln in str(sc["intent"]).splitlines():
        ln = ln.strip()
        if ln.startswith("#"):
            continue
        named.update(SELECTOR.findall(ln))
    if set(sc.get("needs") or []) != named and (sc.get("driver", "intent") == "intent"):
        p.append(f"{who}: needs {sorted(set(sc.get('needs') or []))} is not the set of ids the intent names {sorted(named)}")
    p += mutant_problems(sc, who, ids, len(str(sc["intent"]).splitlines()))
    return p


def mutant_problems(sc: dict, who: str, check_ids: set[str], intent_lines: int) -> list[str]:
    """e2e.md section 3.4: the stored mutants of a scenario."""
    p = []
    ms = sc.get("mutants")
    if not ms:
        return [] if sc.get("unrun") else [f"{who}: no mutants (a scenario without `unrun: true` stores its mutants)"]
    failed: set[str] = set()
    names = set()
    for m in ms:
        if not isinstance(m, dict) or "id" not in m or not m.get("fails"):
            p.append(f"{who}: a mutant without id or fails")
            continue
        names.add(m["id"])
        for n in list(m.get("delete") or []) + [int(k) for k in (m.get("replace") or {})]:
            if not (1 <= int(n) <= intent_lines):
                p.append(f"{who}: mutant {m['id']} names line {n}, outside the intent")
        for c in m["fails"]:
            if c not in check_ids:
                p.append(f"{who}: mutant {m['id']} lists unknown check {c}")
        failed.update(m["fails"])
    if "no-gesture" not in names:
        p.append(f"{who}: the mutant no-gesture is required")
    for c in sorted(check_ids - failed - {"replay"}):
        p.append(f"{who}: check {c} is failed by no mutant")
    return p


JOURNEY_HOST = {"pick-script", "read-file", "binary-write"}
DECODERS = {"png", "pixel-editor", "pack", "gif", "json"}


def journey_problems(sc: dict, caps: set[str]) -> list[str]:
    """e2e.md section 3.5: the format rules of a journey file."""
    p, who = [], sc["_path"]
    prim = sc["primary"] if isinstance(sc["primary"], list) else []
    if len(prim) != 1 or not prim[0].startswith("cap:journey."):
        p.append(f"{who}: a journey has exactly one primary, a cap:journey.<slug> row")
    for c in prim + list(sc.get("shares") or []):
        if c not in caps:
            p.append(f"{who}: {c} is not a capability of the inventory")
    phases = sc["phases"] if isinstance(sc["phases"], list) else []
    if len(phases) < 2:
        p.append(f"{who}: a journey has at least two phases (a restart between them)")
    proved: set[str] = set()
    for ph in phases:
        if not isinstance(ph, dict) or not {"id", "intent", "checks"} <= set(ph):
            p.append(f"{who}: a phase needs id, intent and checks")
            continue
        for pk in ph.get("picks") or []:
            if not str(pk).startswith("fs:") or ".." in str(pk) or ":" in str(pk)[3:] or str(pk)[3:4] in ("/", "\\"):
                p.append(f"{who}: phase {ph['id']}: pick {pk} is not a relative path inside the run directory (fs:name)")
        for ch in ph["checks"]:
            if ch.get("kind") not in CHECK_KINDS:
                p.append(f"{who}: phase {ph['id']}: unknown check kind {ch.get('kind')}")
            if ch.get("kind") == "file":
                pth = str(ch.get("path", ""))
                if not pth or pth.startswith(("/", "\\")) or ".." in pth or ":" in pth:
                    p.append(f"{who}: phase {ph['id']}: file path {pth} leaves the run directory")
                if ch.get("decoder") not in DECODERS:
                    p.append(f"{who}: phase {ph['id']}: file check needs a decoder of {sorted(DECODERS)}")
            if not str(ch.get("because") or "").strip():
                p.append(f"{who}: phase {ph['id']}: check {ch.get('id')} lacks because")
            if ch.get("kind") not in NO_PROOF_KINDS:
                proved.update(ch.get("proves") or [])
    for c in prim:
        if c not in proved:
            p.append(f"{who}: primary {c} is proved by no check")
    if not set(sc.get("requires_host") or []) <= JOURNEY_HOST | {"view-dump", "submenu-intent"}:
        p.append(f"{who}: unknown requires_host entry")
    return p


def coverage(inv: list[dict], scenarios: list[dict]) -> dict:
    """{primary: {cap: [scenario ids]}, uncovered: [cap], doubled: {cap: [ids]}, unknown: [(scenario, cap)], problems: []}"""
    caps = {r["id"] for r in inv}
    primary: dict[str, list[str]] = {}
    problems: list[str] = []
    unknown = []
    for sc in scenarios:
        problems += scenario_problems(sc, caps)
        for c in sc.get("primary") or []:
            if c in caps:
                primary.setdefault(c, []).append(sc.get("id", sc["_path"]))
            else:
                unknown.append((sc.get("id", sc["_path"]), c))
    return {"primary": primary,
            "uncovered": sorted(caps - set(primary)),
            "doubled": {c: v for c, v in primary.items() if len(v) > 1},
            "unknown": unknown, "problems": problems}


def check(defs, spec: Path, errors: list, mode: str | None = None, scenarios: Path | None = None) -> str:
    """Add the coverage errors to `errors`; return the one-line tracked count.  In `tracked` mode a capability without
    a primary scenario is counted, not an error; in `error` mode each one is an error.  Format problems, a doubled
    primary and an unknown capability are errors in both modes."""
    mode = mode or COVERAGE_MODE
    inv = inventory(defs, spec)
    scenarios, problems = load_scenarios(scenarios or SCENARIOS)
    cov = coverage(inv, scenarios)
    shared: dict[str, str] = {}
    for sc in scenarios:
        for c in sc.get("shares") or []:
            if c in shared:
                errors.append(f"{c} is shared by two journeys ({shared[c]}, {sc.get('id')}); a capability shares at most one")
            shared[c] = sc.get("id")
    for p in problems + cov["problems"]:
        errors.append(p)
    for c, ids in sorted(cov["doubled"].items()):
        errors.append(f"{c} is the primary capability of {len(ids)} scenarios ({', '.join(ids)}); exactly one is allowed")
    if mode == "error":
        by_id = {r["id"]: r for r in inv}
        for c in cov["uncovered"]:
            r = by_id[c]
            errors.append(f"{r['path']}:{r['line']}: capability {c} ({r['title']}) has no primary end-to-end scenario")
    return (f"e2e capabilities: {len(inv)}, with a primary scenario: {len(inv) - len(cov['uncovered'])}, "
            f"missing: {len(cov['uncovered'])} ({mode} mode), scenarios: {len(scenarios)}")


# a selector of an intent line (Noema `docs/design/ui-addressing.md` 3.2): `@` then steps; a filter `[..]` may hold quoted spaces
SELECTOR = re.compile(r"@[^\s\[']*(?:\[[^\]]*\][^\s\[']*)*")


def selftest() -> tuple[int, int]:
    """The e2e negative fixtures of validator-fixtures.md section 4: (passed, failed).  Each builds one scenario in memory
    and states the one error the coverage rules must report for it."""
    caps = {"cap:a.one", "cap:a.two"}
    good = {"_path": "x/ok.yaml", "id": "ok", "title": "t", "primary": ["cap:a.one"], "needs": ["@a/b"], "intent": "click @a/b\n",
            "checks": [{"id": "c", "kind": "canvas", "proves": ["cap:a.one"], "because": "b", "canvas": 1, "assert": [{"pixel": {"at": [0, 0], "rgba": "000000ff"}}]}],
            "mutants": [{"id": "no-gesture", "delete": [1], "fails": ["c"]}]}

    def v(**kw):
        d = {**good, **kw}
        return d

    cases = [
        ("a good scenario has no problem", v(), []),
        ("unknown capability", v(primary=["cap:a.zzz"]), ["is not a capability of the inventory"]),
        ("primary proved by no check", v(checks=[{**good["checks"][0], "proves": ["cap:a.two"]}], primary=["cap:a.one"], also=["cap:a.two"]), ["proved by no check"]),
        ("transcript-echo check", v(checks=[{**good["checks"][0], "kind": "transcript-echo"}]), ["reads the script's own input"]),
        ("human check proves nothing", v(checks=[{**good["checks"][0], "kind": "human"}]), ["proved by no check"]),
        ("seven primaries", v(primary=[f"cap:a.n{i}" for i in range(7)]), ["lists 7 capabilities"]),
        ("vacuous canvas check", v(checks=[{**good["checks"][0], "assert": [{"blank": {"outside": [0, 0, 1, 1]}}]}]), ["hold on an empty canvas"]),
        ("no mutants", {k: x for k, x in good.items() if k != "mutants"}, ["no mutants"]),
        ("needs not the intent's ids", v(needs=["@a/b", "@a/c"]), ["is not the set of ids"]),
        ("no check without because", v(checks=[{**good["checks"][0], "because": ""}]), ["lacks proves or because"]),
    ]
    ok = bad = 0
    for name, sc, want in cases:
        got = scenario_problems(sc, caps)
        hit = (not got) if not want else all(any(w in g for g in got) for w in want)
        print(("PASS " if hit else "FAIL ") + "e2e fixture: " + name + ("" if hit else f" (got {got})"))
        ok, bad = ok + bool(hit), bad + (not hit)
    # two scenarios claim one capability
    cov = coverage([{"id": "cap:a.one"}, {"id": "cap:a.two"}], [v(), {**v(), "id": "ok2", "_path": "x/ok2.yaml"}])
    hit = list(cov["doubled"]) == ["cap:a.one"] and cov["uncovered"] == ["cap:a.two"]
    print(("PASS " if hit else "FAIL ") + "e2e fixture: a doubled primary and an uncovered capability")
    ok, bad = ok + hit, bad + (not hit)
    return ok, bad


if __name__ == "__main__":
    if sys.argv[1:] == ["selftest"]:
        a, b = selftest()
        print(f"e2e fixtures: {a} passed, {b} failed")
        sys.exit(1 if b else 0)
    sys.path.insert(0, str(Path(__file__).resolve().parent))
    import json
    import specval
    errs: list = []
    d, _r, _t = specval.parse(errs)
    inv = inventory(d, specval.SPEC)
    for r in inv:
        print(f"{r['id']}\t{r['source']}\t{r['title']}")
    if "--json" in sys.argv:
        Path(sys.argv[sys.argv.index("--json") + 1]).write_text(json.dumps(inv, indent=1), encoding="utf-8")
    e2: list = []
    print(check(d, specval.SPEC, e2))
    for e in e2:
        print("ERROR", e)
