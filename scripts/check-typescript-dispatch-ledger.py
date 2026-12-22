"""Reconstruct a fixed cohort from two ordinary checked runs and follow it into a third.

Input directories are complete checked-batch benchmark captures. --prior admitted
the constructs, --baseline refused them, --candidate is optional. --archive
cross-checks a previously recorded delta TSV; it never supplies the identities.
Output is a fresh directory. No source code, compiler or Noema process is run.

A verdict here is a translation outcome. Neither a successful entry, a typed
definition, a host effect annotation nor a dispatch reference proves behavior.
The dependency chain is the reported failing path; competing module effects and
entry barriers are recorded separately. Never infer a recovery from an absent row.
Positive DEF-EDGE records include direct definition references, exact heap
slots and allocated closure identities. They describe structural dependencies,
not necessarily executed paths. A general-reference count requires a path in
the candidate back to the *same* checked terminal with a matching DISPATCH
observation. It does not certify generality, specialization validity, or call
behavior. Host-capable wrappers are distinguished from direct request sites.
"""

import argparse
from collections import Counter, defaultdict, deque
import csv
from dataclasses import dataclass, field
import hashlib
import json
from pathlib import Path
import re


ADMITTED = {"TRANSLATED", "HOST-RELATIVE"}
FAMILIES = {"builtin-symbol": "symbol", "regexp-prototype": "regexp"}


def check(condition, message):
    if not condition:
        raise ValueError(message)


@dataclass
class Row:
    key: str
    status: str
    reason: str = ""
    node: str = ""
    site: str = ""
    via: str = "-"
    endpoint: tuple = ()
    dispatch: set = field(default_factory=set)


def read_report(directory, program):
    """Cross-check ordered outcomes, native up rows, counts and graph endpoints."""
    report = directory / f"05-jscensus-{program}.out"
    check((directory / f"04-both-{program}.status").read_text().strip() == "0",
          f"unsuccessful checked program {program}")
    rows, nodes, entries, barriers, effects, states = {}, {}, {}, {}, {}, {}
    edges, routes, terminals = defaultdict(set), [], Counter()
    summary, totals, complete, refused = {}, Counter(), None, []
    for line in report.read_text(encoding="utf8").splitlines():
        tag, _, data = line.partition(" ")
        if tag in ADMITTED or tag == "REFUSED":
            if tag == "REFUSED":
                key, detail = data.rsplit(" js.refused.", 1)
                reason, _ = detail.split(" at ", 1)
                refused.append(key)
            else:
                key, reason = data, ""
            check(key not in rows, f"{report}: ambiguous construct identity {key}")
            rows[key] = Row(key, tag, reason)
            totals[tag] += 1
        elif tag in {"EVIDENCE", "CENSUS", "JS-CENSUS-OK"}:
            summary.update({k: int(v) for k, v in re.findall(r"\b([\w-]+)=(\d+)", data)})
            if tag == "JS-CENSUS-OK":
                complete = len(rows)
        elif tag == "CAUSE":
            node, via, kind, end, reason, site, key = data.split(" ", 6)
            row = rows[key]
            check(node not in nodes and not row.node and row.status == "REFUSED" and
                  reason == "js.refused." + row.reason, f"{report}: invalid cause for {key}")
            row.node, row.via, row.site, row.endpoint = node, via, site, (kind, end)
            nodes[node] = row
        elif tag == "IMPACT":
            count, kind, end = data.split()
            terminals[kind, end] += int(count)
        elif tag == "EFFECTS":
            i, count, ids = data.split(" ")
            ids = ids.split(",") if ids else []
            check(i not in effects and len(ids) == int(count), f"{report}: invalid effect set {i}")
            effects[i] = ids
        elif tag == "STATE":
            node, site, decl, i = data.split()
            check(node not in states, f"{report}: duplicate state blocker {node}")
            states[node] = (site, decl, i)
        elif tag == "ENTRY-BLOCKED":
            i, name = data.split(" ", 1)
            check(i not in entries, f"{report}: duplicate entry {i}")
            entries[i] = name
        elif tag == "ENTRY-BARRIER":
            i, phase, source, offset, prior, name = data.split(" ", 5)
            check(entries[i] not in barriers and phase in {"link", "evaluation"},
                  f"{report}: invalid entry barrier {i}")
            barriers[entries[i]] = (phase, name, offset, prior)
        elif tag == "DISPATCH":
            routes.append(data.split(" ", 2))
        elif tag == "DEFINITION":
            node, key = data.split(" ", 1)
            routes.append((node, "", key))
        elif tag == "DEF-EDGE":
            caller, callee, role = data.split()
            check(role in {"reference", "cell", "function", "closure"}, f"{report}: bad edge {data}")
            edges[caller].add(callee)
        elif tag in {"UNTYPED", "CONDITIONAL"}:
            raise ValueError(f"{report}: expected ordinary typechecked definitions, got {tag}")
    check(len(rows) == complete == summary["constructs"] == summary["upRows"] and
          (summary["exact"], summary["host-relative"], summary["refused"]) ==
          (totals["TRANSLATED"], totals["HOST-RELATIVE"], totals["REFUSED"]),
          f"{report}: incomplete or inconsistent construct evidence")
    check(refused == [r.key for r in nodes.values()] and
          Counter(r.endpoint for r in nodes.values()) == terminals and set(entries.values()) == set(barriers),
          f"{report}: inconsistent blocker inventory")
    with (directory / f"up-{program}.tsv").open(encoding="utf8") as up:
        for row, line in zip(rows.values(), up, strict=True):
            _, key, state, _, detail = line.rstrip("\r\n").split("\t")
            check(key == row.key and (state == "defined" if row.status in ADMITTED else
                  state == "refused" and detail == "js.refused." + row.reason),
                  f"{report}: inconsistent up evidence for {row.key}")
    for node, kind, key in routes:
        row = rows[key]
        check(row.status in ADMITTED and (not row.node or row.node == node) and
              nodes.get(node, row) is row, f"{report}: inconsistent definition {key}")
        row.node = node
        nodes[node] = row
        if kind:
            row.dispatch.add(kind)
    check(not routes or all(r.node for r in rows.values()), f"{report}: incomplete identity evidence")
    for node, (site, decl, i) in states.items():
        check(nodes[node].site == site and int(decl) > 0 and all(n in nodes for n in effects[i]),
              f"{report}: inconsistent module effect at {node}")
    for caller, callees in edges.items():
        check(all(n in nodes and nodes[n].status in ADMITTED for n in {caller, *callees}),
              f"{report}: unresolved definition edge from {caller}")
    return rows, nodes, barriers, {n: (d, effects[i]) for n, (_, d, i) in states.items()}, edges


def failure_chain(row, nodes):
    path = []
    current = row.node
    while current in nodes and current not in path:
        path.append(current)
        if nodes[current].via == "-":
            end = ("stop", current)
            break
        current = nodes[current].via
    else:
        end = (("cycle", str(min(map(int, path[path.index(current):])))) if current in path
               else ("missing", current))
    check(row.endpoint == end, f"broken dependency chain {row.key} {end} vs {row.endpoint}")
    return path


def reference_closure(nodes, edges, targets):
    """Propagate direct observations through emitted positive edges, including cycles.

    Keep original endpoint identifiers separate. A different call of the same
    operation in a sibling definition cannot account for the lost dependency.
    """
    callers = defaultdict(set)
    for caller, children in edges.items():
        for child in children:
            callers[child].add(caller)
    result = defaultdict(set)
    todo = deque()
    for node, row in nodes.items():
        if row.status in ADMITTED:
            result[node].update(row.dispatch)
            if node in targets:
                result[node].add(("terminal", node))
            if result[node]:
                todo.append(node)
    while todo:
        node = todo.popleft()
        for caller in callers[node]:
            if not result[node] <= result[caller]:
                result[caller].update(result[node])
                todo.append(caller)
    return result


def reference_summary(records, closure, stats):
    """Reported references can overlap and may be on a dormant branch."""
    for r in records.values():
        if r.status not in ADMITTED:
            continue
        if not r.node:
            stats["no-node-evidence"] += 1
            continue
        stats["admitted-with-node"] += 1
        stats.update("direct-" + v for v in r.dispatch)
        kinds = {k for k in closure[r.node] if isinstance(k, str)}
        stats.update("reachable-" + v for v in kinds)
        if kinds & set(FAMILIES.values()):
            stats["reachable-general"] += 1
        if any(k.endswith("-specialized") for k in kinds):
            stats["reachable-specialization"] += 1
        if r.status == "HOST-RELATIVE":
            if "external" in kinds:
                stats["host-row-request-reference"] += 1
            elif "external-maybe" in kinds:
                stats["host-row-conditional-handler-only"] += 1
            else:
                stats["host-row-no-external-witness"] += 1


def account_route(row, path, nodes, definitions, edges, states, closure, candidate, program):
    """Distinguish reachability from a cleared state prerequisite.

    A rejected initializer can be a conservative interference witness for
    a *different* binding. It is incorrect to insert a call edge between
    them. Require every ordinary link up to the reader, a live reference
    to the actual cell and a matching native operation in the previously
    rejected initializer. Also allow a literal moved into a closure only
    when a unique referenced closure contains its original source span.
    """
    category, witness = row["result"], ""
    if category != "admitted-route-unverified":
        return dict(row, category=category, witness=witness)
    first, last = path[0], path[-1]
    family = FAMILIES[nodes[last].reason]

    def reaches(n, end):
        return ("terminal", end) in closure[n]

    if "incomplete" in closure[first] or not all(n in definitions and definitions[n].status in ADMITTED for n in path):
        return dict(row, category=category, witness="incomplete chain")
    for i, n in enumerate(path[:-1]):
        if n not in states or last not in states[n][1] or i + 2 != len(path):
            continue
        read = states[n][0]
        if (family in definitions[last].dispatch and reaches(first, n) and reaches(n, read)
                and all(reaches(p, q) for p, q in zip(path[:i], path[1:i + 1]))):
            category = "cleared-state-prerequisite"
            witness = f"reader={n} live-cell={read} potential-effect={last}"
    if first == last and family == "regexp":
        kids = [k for k in edges[first] if {"regexp", "regexp-literal"} <= definitions[k].dispatch
                and definitions[k].key.startswith("closure:")]
        if len(kids) == 1:
            code = kids[0]
            _, loc = inventory(candidate, program, {first, code, nodes[last].site})

            def includes(x, y):
                return loc[x][0] == loc[y][0] and loc[x][3] <= loc[y][3] and loc[x][4] >= loc[y][4]

            if includes(first, code) and includes(code, nodes[last].site):
                category = "nested-closure-reference"
                witness = f"{first} -> {code} owns {nodes[last].site}"
    return dict(row, category=category, witness=witness)


def inventory(directory, program, wanted):
    """Pin every source file, compiler option and node coordinate.

    The checker may attach additional symbol evidence to an existing node,
    shifting interning IDs. Those IDs are not source positions.
    """
    files, sites, fingerprint = {}, {}, hashlib.sha256()
    wanted_bytes = {n.encode() for n in wanted}
    with (directory / f"export-{program}.tsx1").open("rb") as source:
        for line in source:
            if line.startswith((b"TOOL ", b"HOST ", b"OPTIONS ", b"FILE ")):
                fingerprint.update(line)
                if line.startswith(b"FILE "):
                    _, i, name, digest, _ = line.split()
                    files[i] = (bytes.fromhex(name.decode()).decode("utf-16-be"), digest.decode())
            elif line.startswith(b"NODE "):
                prefix, _, _ = line.rsplit(b" ", 2)
                fingerprint.update(prefix + b"\n")
                if line.split(b" ", 3)[2] in wanted_bytes:
                    _, f, n, _, kind, start, end, ln, col, _ = prefix.split()
                    path, digest = files[f]
                    check(n.decode() not in sites, f"duplicate checked node {program}/{n}")
                    sites[n.decode()] = (path, digest, kind.decode(), int(start), int(end), int(ln), int(col))
    check(wanted <= sites.keys(), f"missing checked nodes {program}: {wanted - sites.keys()}")
    return fingerprint.hexdigest(), sites


def location(site):
    path, _, kind, start, end, line, column = site
    return f"{path}:{line}:{column} {kind} [{start},{end})"


def program_ids(directory):
    return {p.stem.split("-")[-1] for p in directory.glob("05-jscensus-*.out")}


def outcome(row):
    return (row.reason or row.status) if row else "ABSENT"


def write_table(path, rows):
    with path.open("w", encoding="utf8", newline="") as out:
        writer = csv.DictWriter(out, list(rows[0]), delimiter="\t", lineterminator="\n")
        writer.writeheader()
        writer.writerows(rows)


def compare(args):
    directories = [args.prior, args.baseline]
    if args.candidate:
        directories.append(args.candidate)
    programs = program_ids(args.baseline)
    check(programs and all(program_ids(d) == programs for d in directories), "checked program set changed")
    for name in ("plan.json", "units.tsv", "toolchain.json", "files.txt"):
        obj = (args.baseline / name).read_bytes()
        check(all((d / name).read_bytes() == obj for d in directories), f"baseline input differs: {name}")
    ledger, changes, connections, attribution = [], [], {}, []
    stats = defaultdict(Counter)
    identities = {}
    for u in sorted(programs, key=int):
        runs = [read_report(d, u) for d in directories]
        previous, baseline = runs[0][0], runs[1][0]
        _, nodes, barriers, states, _ = runs[1]
        new, definitions, blocked, _, edges = runs[-1]
        for label, (records, _, gates, _, _) in zip(("prior", "baseline", "candidate"), runs):
            stats[label].update(r.status for r in records.values())
            stats[label]["blocked_entries"] += len(gates)
            stats[label]["constructs"] += len(records)
        cohort, wanted = {}, set()
        for key, r in baseline.items():
            if r.status != "REFUSED" or r.endpoint[0] != "stop":
                continue
            if nodes[r.endpoint[1]].reason not in FAMILIES:
                continue
            if key not in previous or previous[key].status not in ADMITTED:
                continue
            path = failure_chain(r, nodes)
            cohort[key] = path
            wanted.update(path)
            wanted.update(nodes[n].site for n in path)
        snapshots = [inventory(d, u, wanted) for d in directories]
        check(all(v == snapshots[0] for v in snapshots), f"checked input or node positions changed in {u}")
        signature, sites = snapshots[0]
        identities[u] = signature
        targets = {node for chain in cohort.values() for node in chain}
        targets.update(states[n][0] for n in list(targets) if n in states)
        closure = reference_closure(definitions, edges, targets)
        if args.candidate:
            reference_summary(new, closure, stats["candidate_references"])
        for key, path in cohort.items():
            first, last = nodes[path[0]], nodes[path[-1]]
            owner, digest = sites[first.node][:2]
            after = new.get(key)
            if after and after.node:
                check(first.node == after.node, f"construct changed checked identity {u}/{key}")
            family = FAMILIES[last.reason]
            before_gate = barriers.get(owner, ("", "", "", ""))
            after_gate = blocked.get(owner, ("", "", "", ""))
            positive = after is not None and after.status in ADMITTED
            references = closure[after.node] if positive else set()
            kinds = {k for k in references if isinstance(k, str)}
            routed = ("terminal", last.node) in references
            terminal_kinds = definitions[last.node].dispatch if routed else set()
            if after is None:
                result = "absent-unverified"
            elif positive:
                if "incomplete" in kinds:
                    result = "admitted-route-unverified"
                elif family in terminal_kinds:
                    result = "admitted-general-reference"
                elif family + "-specialized" in terminal_kinds:
                    result = "admitted-specialization-reference"
                else:
                    result = "admitted-route-unverified"
            else:
                result = "still-refused"
            endpoint = ""
            if after and not positive:
                chain = failure_chain(after, definitions)
                endpoint = definitions[chain[-1]].reason if after.endpoint[0] == "stop" else after.endpoint[0]
                result += "-same-family" if endpoint == last.reason else "-other-prerequisite"
            stats[family]["total"] += 1
            stats[family]["direct" if len(path) == 1 else "transitive"] += 1
            stats[family]["entry_" + (before_gate[0] or "unblocked")] += 1
            stats[family]["original_" + previous[key].status] += 1
            if args.candidate:
                stats[family + "_outcomes"][result] += 1
                if positive:
                    stats[family + "_admitted"][after.status] += 1
                    stats[family + "_admitted"]["entry_" + (after_gate[0] or "unblocked")] += 1
            ledger.append(dict(program=u, construct=key, ordinal=1, path=owner, source_hash=digest,
                               node=first.node, declaration=location(sites[first.node]), prior=previous[key].status,
                               immediate=first.reason, site=location(sites[first.site]), via=",".join(path),
                               terminal=last.reason, terminal_key=last.key, terminal_site=location(sites[last.site]),
                               barrier="|".join(before_gate) if before_gate[0] else "",
                               candidate=outcome(after) if args.candidate else "", candidate_endpoint=endpoint if args.candidate else "",
                               candidate_barrier="|".join(after_gate) if args.candidate and after_gate[0] else "",
                               references=",".join(sorted(kinds)), result=result if args.candidate else ""))
            if args.candidate:
                accounted = account_route(ledger[-1], path, nodes, definitions, edges, states, closure, args.candidate, u)
                attribution.append(accounted)
                stats[family + "_attribution"][accounted["category"]] += 1
            for n in path:
                decl, effects = states.get(n, ("", []))
                row = nodes[n]
                connections[u, n] = dict(program=u, node=n, construct=row.key, reason=row.reason,
                                         declaration=location(sites[n]), site=location(sites[row.site]),
                                         via=row.via, read_binding=decl, possible_effects=",".join(effects))
        if args.candidate:
            for key in sorted(baseline.keys() | new.keys()):
                old, newrow = baseline.get(key), new.get(key)
                x, y = outcome(old), outcome(newrow)
                kind = "cohort" if key in cohort else "other"
                if old and newrow and old.node and newrow.node:
                    check(old.node == newrow.node, f"node mismatch {u}/{key}")
                if x != y:
                    changes.append(dict(program=u, construct=key, before=x, after=y, population=kind))
                transition = (old.status if old else "ABSENT") + " -> " + (newrow.status if newrow else "ABSENT")
                stats[kind + "_transitions"][transition] += 1
    check(ledger, "no confirmed losses in the selected families")
    if args.archive:
        with args.archive.open(encoding="utf8", newline="") as archive:
            expected = Counter((r["program"], r["construct"], r["ordinal"], r["path"], r["before"], r["after"],
                                r["after_endpoint"]) for r in csv.DictReader(archive, delimiter="\t")
                               if r["transition"] == "lost" and r["after_endpoint"] in FAMILIES)
        actual = Counter((r["program"], r["construct"], str(r["ordinal"]), r["path"], r["prior"], r["immediate"],
                          r["terminal"]) for r in ledger)
        check(actual == expected, f"archived cohort differs: {sum((expected-actual).values())} missing, "
                                  f"{sum((actual-expected).values())} extra")
    args.out.mkdir(parents=True, exist_ok=False)
    write_table(args.out / "losses.tsv", ledger)
    write_table(args.out / "prerequisites.tsv", list(connections.values()))
    if args.candidate:
        check(len(attribution) == len(ledger), "incomplete attribution")
        write_table(args.out / "attribution.tsv", attribution)
    if changes:
        write_table(args.out / "changes.tsv", changes)
    summary = json.dumps(stats, sort_keys=True, indent=2)
    (args.out / "counts.json").write_text(summary + "\n", encoding="utf8")
    (args.out / "inputs.json").write_text(json.dumps(identities, sort_keys=True, indent=2) + "\n", encoding="utf8")
    print(summary)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    for arg in ("prior", "baseline", "candidate", "archive", "out"):
        parser.add_argument("--" + arg, type=Path, required=arg in {"prior", "baseline", "out"})
    compare(parser.parse_args())
