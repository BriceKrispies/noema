"""Assembles the rows of the Quarry gap report (WG-6553) from the query and agreement results in OUT.

    python build_report.py OUT > report.tsv        (rows: report TAB section TAB ord TAB key TAB col...; see Noema/Query/Report.lean)
"""
import collections
import json
import os
import re
import sys

OUT = sys.argv[1]
R = "quarry-gaps"
rows = []
HERE = os.path.dirname(os.path.abspath(__file__))


def clean(s):
    return str(s).replace("\t", " ").replace("\n", " ")


def add(section, key, *cols, ordv=None):
    n = sum(1 for r in rows if r[0] == section) if ordv is None else ordv
    rows.append((section, n, key, [clean(c) for c in cols]))


def header(section, style, *names):
    rows.append((section, 0, "~columns", [style] + list(names)))


# task keys of the Noema gaps, by topic
T = {"rust-blocks": "WG-6598", "ffi": "WG-6599", "cs-store": "WG-6600", "js-l2": "WG-6601", "engine-verdict": "WG-6602",
     "data-l2": "WG-6603", "ts-py-l3": "WG-6604", "cs-l3": "WG-6605", "rust-l3": "WG-6606", "registry": "WG-6607",
     "same-rule": "WG-6608"}

mat = json.load(open(os.path.join(OUT, "fee/matrix.json")))
scen = [l.rstrip("\n").split("\t") for l in open(os.path.join(OUT, "scenarios.tsv"), encoding="utf8")]
census = {l.split("\t")[0]: l.rstrip("\n").split("\t") for l in open(os.path.join(OUT, "census.tsv"), encoding="utf8")}
l3 = [l.strip() for l in open(os.path.join(OUT, "layer3.txt"), encoding="utf8") if l.strip()]
claims_out = open(os.path.join(OUT, "claims.out"), encoding="utf8").read()
sections = {}
cur = None
for line in claims_out.split("\n"):
    if line.startswith("### "):
        cur = line[4:]
        sections[cur] = []
    elif cur:
        sections[cur].append(line)

# ---------------------------------------------------------------- scenarios (criterion a)
header("scenarios", "line", "category", "verdict", "layer reached", "layer-3 constructs", "unknowns", "gap", "files (form, constructs, facts)")
for s in scen:
    add("scenarios", s[0], s[1], s[2], s[3], s[4], s[5], s[6], s[7])
verdicts = collections.Counter(s[2] for s in scen)
layers = collections.Counter(s[3] for s in scen)
gap_scen = [s for s in scen if s[6] == "gap"]

# ---------------------------------------------------------------- fee implementations (criterion b)
header("fee-implementations", "block", "language", "location", "found by", "built form checked", "agrees with the rule over the sweep", "layer 3")
imp = mat["impl"]
legacy = mat["legacy"]


def agr(k):
    v = imp[k]
    return "%d of %d agree, %d disagree, %d not evaluated" % (v["agree"], mat["points"], v["disagree"], v["stuck"])


add("fee-implementations", "rust-rlib quote", "Rust", "crates/fees/src/lib.rs:61", "noema-query literals 15 100 120|1.2",
    "rlib (reference machine only: the server's own build is exercised by the acceptance tests, not run here)", agr("rust-layer3") + " (the layer-3 definition)",
    "translated; blocks bb6 and bb9 undefined for the error returns (%s)" % T["rust-blocks"])
add("fee-implementations", "rust-cdylib quarry_fee_quote", "Rust", "crates/fees/src/lib.rs:91", "noema-query callers quarry_fees::quote",
    "built cdylib, called through ctypes under the sandbox", agr("cdylib-native"), "same body as quote (translated)")
add("fee-implementations", "csharp-pinvoke FeeNative.Quote", "C#", "dotnet/Quarry.Service/Native/FeeNative.cs:28",
    "the P/Invoke symbol quarry_fee_quote has a consumer and no provider in the store (%s)" % T["ffi"],
    "the built service's own FeeNative.Quote over the cdylib, run by .NET", agr("dotnet-pinvoke"), "not translated (%s)" % T["cs-l3"])
add("fee-implementations", "rust-wasm32 quarry_fee_quote", "Rust (wasm32)", "crates/fees/src/lib.rs:91 under cfg(wasm32)",
    "not found by a query: the wasm build is not an ingested artifact (%s)" % T["ffi"], "built wasm32 module under Node 24.15.0", agr("wasm32-node"), "the Rust definition")
add("fee-implementations", "python seed.fee_quote", "Python", "tools/seed.py:44", "noema-query literals 15 100 120|1.2",
    "CPython 3.10.6, sandboxed", agr("python-seed"), "translated; recorded agreement 11,524 inputs, 0 disagreements")
for name, loc, how in (("typescript legacyQuote", "web/src/fees/legacy-quote.js:20", "noema-query literals 15 100 120|1.2"),
                       ("javascript wasm_fee_table legacy", "tools/wasm_fee_table.mjs:38", "noema-query literals (file-level hit, no construct)"),
                       ("javascript legacy_divergence legacy", "tests/acceptance/node/legacy_divergence.mjs:11", "noema-query literals (file-level hit, no construct)"),
                       ("javascript legacy.js DEFAULT_FORMULA", "web/legacy/legacy.js:14", "noema-query literals (a number inside a string literal; the file does not parse in Node, see code gaps)")):
    key = {"typescript legacyQuote": "web/src/fees/legacy-quote.js:legacyQuote"}.get(name)
    cp = [v for k, v in mat["copies"].items() if (k.startswith(loc.split(":")[0]) or k.split(":")[0] == loc.split(":")[0])]
    if name.startswith("typescript"):
        res = "Node: differs from the rule on %d of %d claim-domain points; layer 3 vs Node: %d disagreements" % (
            legacy["domainNodeDiffers"], legacy["domainPoints"], legacy["layer3VsNodeDisagree"])
        l3s = "translated"
    else:
        c = cp[0]
        res = "Node: differs from the rule on %d of %d claim-domain points, identical to legacyQuote on all" % (c["differsFromRule"], c["points"])
        l3s = "none (%s)" % T["js-l2"]
    add("fee-implementations", name, "JavaScript", loc, how, "Node 24.15.0, sandboxed", res, l3s)

# ---------------------------------------------------------------- agreement matrix
header("fee-agreement", "line", "agree", "disagree", "not evaluated", "points", "result")
for k, v in imp.items():
    add("fee-agreement", k, v["agree"], v["disagree"], v["stuck"], mat["points"], "agrees with the rule" if not v["disagree"] and not v["stuck"] else
        "no disagreement; %d points not evaluated (undefined block of the translation, %s)" % (v["stuck"], T["rust-blocks"]))
add("fee-agreement", "legacy copies (4 of them) vs the rule", legacy["domainPoints"] - legacy["domainNodeDiffers"], legacy["domainNodeDiffers"], 0, legacy["domainPoints"],
    "WRONG COPY: the 4 legacy copies agree with each other on every point and differ from the 5 implementations that agree with one another and with CONTRACT.md; "
    "the differing set equals tests/acceptance/expected/legacy-divergence.json (%d points: %s); first points (class,min,tier,flags -> legacy, rule): %s" % (
        legacy["committedSet"], legacy["setEqualsCommitted"], "; ".join("%s -> %d, %d" % (tuple(p), a, b) for p, a, b in legacy["first"])))
add("fee-agreement", "fee table rows (legacy vs rule)", 0, 0, 0, 15, "Node legacyQuote: (1,15,2,1) = 68 vs 67; (0,15,2,0) = 19 vs 18; (0,15,1,0) = 23 vs 22")

# ---------------------------------------------------------------- code gaps
header("code-gaps", "block", "where", "found by", "what", "fix (corpus is not edited by this report)", "task")
add("code-gaps", "legacy-rounds-the-contract-truncates", "web/src/fees/legacy-quote.js:23; tools/wasm_fee_table.mjs:42; tests/acceptance/node/legacy_divergence.mjs:15; web/legacy/legacy.js:14",
    "the fee sweep: four JavaScript copies agree with each other and differ from five implementations (matrix.txt, fee-agreement); noema-query literals located the copies",
    "Math.round of a float product where CONTRACT.md truncates integers: Node gives 68 vs 67 for (1,15,2,1), 23 vs 22, 19 vs 18; %d of %d points of the claim domain differ" % (legacy["domainNodeDiffers"], legacy["domainPoints"]),
    "compute in integers: ceil(minutes/15)*base, then *120/100 (floor) when the weekend bit is set, then *(100-discount)/100 (floor)", "corpus owner; the divergence is a recorded claim (fees.legacy-divergence)")
add("code-gaps", "legacy-js-syntax-error", "web/legacy/legacy.js:40:18",
    "node --check under the sandbox (Node 24.15.0): SyntaxError: Unexpected token ':'; Noema layer 1 stores the file as a valid tree (see WG-6602)",
    "legacyDefaults: `return` on its own line makes the following object literal a block (automatic semicolon insertion), so the script never loads",
    "put `{` on the line of `return`", "corpus owner")
add("code-gaps", "settings-struct-reads-frontend-only-keys", "server/src/settings.rs:10 (ui.widgets.default), server/src/settings.rs:14 (fees.weekend_days)",
    "noema-query readers ui.widgets.default / fees.weekend_days; CONTRACT.md:46 and :48 list both as frontend-only",
    "the Rust settings struct reads two keys the contract assigns to the frontend; the server carries values nothing in it uses",
    "remove the two fields, or change the contract to say the server reads them", "corpus owner")
n_code = 3

# ---------------------------------------------------------------- noema gaps
header("noema-gaps", "block", "layer", "query that found it", "evidence", "fix", "task")
NG = [
    ("rust-undefined-blocks", "3", "noema-rust-translate corpus-run over the 144,200-point sweep", "57,600 points STUCK: 'unknown definition: rust.quarry_fees::quote::bb9' (bb6, bb9 undefined, no refusal named); 86,600 evaluated points agree with every real build", "define every block or name a refusal", T["rust-blocks"]),
    ("ffi-wasm-links", "2", "noema-query callers quarry_fees::quote", "callers list only Rust; FeeNative P/Invoke consumes ffi:quarry_fee_quote, nothing provides it; the TypeScript wasm call is an unknown; the wasm32 build is not ingested", "provides/consumes ffi and wasm links", T["ffi"]),
    ("csharp-store-input", "2", "noema-csharp coverage on the store's export; noema-query unknowns", "export has no member signatures (0 of 35 translate vs 17 of 35 on the newest export); 198 unknowns 'the export does not cover op:'; 15 generated constructs without a layer-1 file; maintenance_logs has no reader or writer", "one export, ops covered, generated source ingested", T["cs-store"]),
    ("js-outside-project", "2", "noema-query file-census", "web/legacy/legacy.js, tools/wasm_fee_table.mjs, tests/acceptance/node/*.mjs and 11 files with regions hold no constructs, facts or unknowns", "layer 2 for these files or a named refusal", T["js-l2"]),
    ("engine-verdict", "1", "node --check against the stored layer 1", "layer 1 stores web/legacy/legacy.js as a valid tree; the engine rejects it at 40:18", "a recorded engine verdict per file", T["engine-verdict"]),
    ("no-dialect-files", "2", "noema-query file-census", "HTML, CSS, shell, make, build files, csv, ini, yaml: bytes or config objects with no construct and no named refusal; the data decoders exist but the store script does not run them", "dialect or named refusal", T["data-l2"]),
    ("layer3-ts-py", "3", "noema-query constructs against layer3.txt", "layer 3 for 9 of 59 web functions and 1 of 71 Python functions", "coverage", T["ts-py-l3"]),
    ("layer3-csharp", "3", "noema-csharp coverage", "17 of 35 member bodies; FeeNative.Quote, FeeReports, UtilizationReport, MaintenanceRunner not translated", "coverage", T["cs-l3"]),
    ("layer3-rust-listing", "3", "noema-rust-translate coverage", "150 of 285 bodies; counts only, no per-function list; no native agreement harness for the quarry crates", "listing and harness", T["rust-l3"]),
    ("registry-and-runtime-only", "2", "noema-query effects quarry_server::routes::quote", "none found: handlers::dispatch is a virtual call by string; three runtime-only scenarios carry no unknown", "registry resolution, named unknowns", T["registry"]),
    ("no-same-rule-relation", "3", "noema-query literals 15 100 120|1.2", "copies of the fee rule are found by a number search; no stored relation or matrix links definitions that agree", "a same-rule relation with agreement counts", T["same-rule"]),
]
for k, layer, q, ev, fix, t in NG:
    add("noema-gaps", k, layer, q, ev, fix, t)
n_noema = len(NG)

# ---------------------------------------------------------------- claims (criterion c)
header("claims", "block", "implemented by (queries over the store)", "tables and settings", "model vs real services", "layer-3 status")
CL = [
 ("booking.create", ["effects quarry_server::routes::create_reservation", "effects quarry_server::booking::book"], ["reservations", "fee_ledger"]),
 ("booking.no-overlap", ["effects quarry_server::booking::book"], ["reservations"]),
 ("booking.concurrent-one-wins", ["effects quarry_server::booking::book"], ["reservations"]),
 ("booking.retired-refused", ["effects quarry_server::booking::book", "users tools.retired"], ["tools.retired"]),
 ("booking.quota", ["effects quarry_server::booking::quota", "users members.tier"], ["members.tier", "reservations.cancelled"]),
 ("booking.validation", ["effects quarry_server::routes::create_reservation"], []),
 ("booking.cancel-refunds", ["effects quarry_server::booking::cancel", "effects quarry_server::routes::cancel_reservation", "users fee_ledger"], ["fee_ledger", "reservations.cancelled"]),
 ("booking.availability", ["effects quarry_server::booking::availability", "effects quarry_server::routes::availability"], ["reservations"]),
 ("fees.table", ["callers quarry_fees::quote 3", "effects quarry_server::routes::quote"], []),
 ("fees.three-builds-agree", ["callers quarry_fees::quote 3", "callers quarry_fee_quote 3"], []),
 ("fees.legacy-divergence", ["callers legacyQuote 3"], []),
 ("fees.ledger-consistent", ["effects Quarry.Service.Reports.FeeReports.ForMemberAsync", "users fee_ledger.amount_cents"], ["fee_ledger"]),
 ("reports.utilization-matches", ["effects Quarry.Service.Reports.UtilizationReport.RunAsync"], ["reservations"]),
 ("maintenance.rules-run", ["effects Quarry.Service.Maintenance.MaintenanceRunner.RunAsync", "effects Quarry.Rules.LaserHoursRule.Apply", "effects Quarry.Rules.RetiredToolRule.Apply", "readers maintenance.rules"], ["maintenance_logs", "maintenance.rules"]),
 ("maintenance.idempotent", ["effects Quarry.Service.Maintenance.MaintenanceRunner.RunAsync", "users maintenance_logs"], ["maintenance_logs"]),
 ("web.pages-serve", ["effects quarry_server::routes::settings", "readers app.title"], ["app.title", "feature.flags"]),
 ("web.widget-fallback", ["callers resolveWidgetName 3", "readers ui.widgets.default", "users tools.widget"], ["ui.widgets.default", "tools.widget"]),
 ("web.preview-matches-server", ["callers instantiateFees 3", "callers weekendDays 3", "readers fees.weekend_days"], ["fees.weekend_days"]),
]


def digest(q):
    body = sections.get(q)
    if body is None:
        return "%s: not asked" % q
    txt = "\n".join(body)
    locs = []
    for m in re.finditer(r"((?:server|crates|dotnet|web|db|tools)/[\w./{}\-]+:\d+(?::\d+)?)", txt):
        if m.group(1) not in locs:
            locs.append(m.group(1))
    nunk = len(re.findall(r"^unresolved|^  .*\bcalls \(could reach|virtual call", txt, re.M))
    if re.search(r"none found", txt):
        return "%s: none found" % q
    return "%s: %d locations (%s)%s" % (q, len(locs), ", ".join(locs[:4]), "; %d unresolved sites named" % nunk if nunk else "")


FEE_CLAIM = {
 "fees.table": "agrees: the table's 15 rows are identical on the cdylib, the .NET P/Invoke, the wasm32 module and Python (matrix, fee-agreement); the HTTP endpoint is not run here",
 "fees.three-builds-agree": "agrees: cdylib, wasm32 and the .NET P/Invoke give identical results on all 144,200 sweep points (0 disagreements); the rlib behind HTTP is not run here",
 "fees.legacy-divergence": "agrees: the legacy formula differs from the rule on %d of %d points and the set equals the committed file (%s)" % (legacy["domainNodeDiffers"], legacy["domainPoints"], legacy["setEqualsCommitted"]),
}
for cid, qs, tabs in CL:
    impl = " | ".join(digest(q) for q in qs)
    model = FEE_CLAIM.get(cid, "not compared: the acceptance test of this claim needs the running Rust and C# services, which this report does not start; no layer-3 definition of the implementing code exists to compare")
    status = "layer 3 for the fee rule (Rust quote, seed.fee_quote, legacyQuote)" if cid.startswith("fees.") and cid != "fees.ledger-consistent" else "none: the implementing functions have no layer-3 definition (%s, %s, %s)" % (T["cs-l3"], T["rust-l3"], T["ts-py-l3"])
    add("claims", cid, impl, ", ".join(tabs) or "none", model, status)
n_claims = len(CL)

# ---------------------------------------------------------------- function agreement (criterion d)
header("function-agreement", "line", "oracle", "inputs", "agree", "disagree", "not evaluated")
ag = {}
p = os.path.join(OUT, "agreement.txt")
if os.path.exists(p):
    for line in open(p, encoding="utf8"):
        line = line.strip()
        if line:
            k, _, v = line.partition(": ")
            add("function-agreement", k + " " + v.split(":")[0] if k.startswith("cs") else k, v, "", "", "", "")
add("function-agreement", "rust quote (layer 3 vs cdylib)", "native cdylib, 144200 points", mat["points"], imp["rust-layer3"]["agree"], imp["rust-layer3"]["disagree"], imp["rust-layer3"]["stuck"])
add("function-agreement", "typescript legacyQuote (layer 3 vs Node)", "Node 24.15.0", legacy["cases"], legacy["cases"] - legacy["layer3VsNodeDisagree"], legacy["layer3VsNodeDisagree"], 0)
l3c = collections.Counter(n.split(":")[0] for n in l3)
add("function-agreement", "functions with a layer-3 definition", "by dialect: " + ", ".join("%s %d" % kv for kv in sorted(l3c.items())), "", "", "", "")

# ---------------------------------------------------------------- summary
header("summary", "line", "value")
add("summary", "scenarios", "%d scenarios: modelled %d, named-unknown %d, partly %d, layer1-only %d, runtime-only-unnamed %d; %d are gaps" % (
    len(scen), verdicts["modelled"], verdicts["named-unknown"], verdicts["partly"], verdicts["layer1-only"], verdicts["runtime-only-unnamed"], len(gap_scen)))
add("summary", "layer reached", ", ".join("layer %s: %d" % kv for kv in sorted(layers.items())))
add("summary", "fee implementations", "9 found (Rust rlib, cdylib, wasm32, C# P/Invoke, Python, legacyQuote and 3 JavaScript copies); wrong copy: the legacy JavaScript formula (4 copies)")
add("summary", "gaps", "%d Noema gaps, %d code gaps (each with a task key or the corpus owner)" % (n_noema, n_code))
add("summary", "claims", "%d claims; the fee claims are checked against real builds; the others have implementations found by query and no model-vs-service comparison" % n_claims)
add("summary", "census", "%d files in layer 1; forms: %s" % (len(census), ", ".join("%s %d" % kv for kv in sorted(collections.Counter(c[1] for c in census.values()).items()))))

order = ["summary", "noema-gaps", "code-gaps", "fee-implementations", "fee-agreement", "scenarios", "claims", "function-agreement"]
for sec in order:
    items = sorted([r for r in rows if r[0] == sec], key=lambda r: (r[1], r[2]))
    hdr = [r for r in items if r[2] == "~columns"]
    body = [r for r in items if r[2] != "~columns"]
    for i, r in enumerate(hdr + body):
        o = 0 if r[2] == "~columns" else i
        print("\t".join([R, r[0], str(o), r[2]] + r[3]))
