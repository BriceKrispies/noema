"""Tamper controls for generation, role and occurrence bindings."""
from copy import deepcopy
import unittest

from inventory_audit import encode, parse
from inventory_evidence import inventory, key_of, root_key
from inventory_graph_delta import delta, index
from inventory_ownership import Graph, _paths, checked_ingest, generation
from inventory_roles import ROLES, check_live, check_projection, check_roles
from inventory_store import digest


class Ownership(unittest.TestCase):
    def setUp(self):
        self.sha = digest(b"pinned")
        self.step = dict(id="reader", content=digest(b"reader"), plugin="test",
                         reads=[dict(kind="blob", path="a", mode="100644", gitBlob="c" * 40),
                                dict(kind="blob", path="a", mode="100644", gitBlob="c" * 40),
                                dict(kind="walk", prefix="", filter="**", digest=self.sha),
                                dict(kind="walk", prefix="corpus/", filter="**", digest=digest(b""))],
                         outputs=[dict(id="output", content=self.sha)])
        self.policy = dict(commit="a" * 40, tree="b" * 40, toolHashes=[self.sha],
                           tools={"executable": self.sha}, root="root", files=1,
                           exclusions=["docs/", "corpus/", "projects/"], runtimeTrace=None,
                           sourceRoles=None)
        self.rpc = dict(toolHashes=[self.sha], toolContent=self.sha, root="root", tool="worker",
                        revision=2, snapshot=self.sha, rootContent=self.sha, entries=[
                            dict(path="a", mode="100644", gitBlob="c" * 40, sha256=self.sha,
                                 source="a-id", sourceContent=self.sha, steps=[self.step])])

    def test_report(self):
        raw, stats = generation(self.policy, self.rpc, {}, {})
        self.assertEqual(raw, encode(parse(raw)))
        self.assertEqual(stats["classified"], 0)
        self.assertFalse(stats["runtimeTracePinned"])
        self.assertEqual(stats["crossingEdges"], 4)
        reads = parse(raw)["observations"][self.step["content"]]
        self.assertEqual(reads[2], reads[3])
        self.step["reads"].pop(1)
        changed = generation(self.policy, self.rpc, {}, {})[1]
        self.assertNotEqual(stats["sha256"], changed["sha256"])
        self.assertEqual(stats["occurrences"], changed["occurrences"] + 1)

    def test_repeated_reader_is_not_another_input_occurrence(self):
        self.rpc["entries"][0]["steps"].append(deepcopy(self.step))
        with self.assertRaisesRegex(ValueError, "duplicate reader origin"):
            generation(self.policy, self.rpc, {}, {})

    def projection(self, images=None):
        raw, summary = generation(self.policy, self.rpc, images or {}, {})
        doc = dict(policy=self.policy, policySha256=digest(encode(self.policy)), ownership=summary,
                   snapshot=self.rpc["snapshot"], root=self.rpc["root"], toolHashes=self.rpc["toolHashes"])
        return index(checked_ingest(raw, doc, self.rpc), doc, self.rpc, digest(encode(doc)))

    def test_delta_aligns_readers_across_new_receipts(self):
        old = self.projection()
        self.step.update(id="next-reader", content=digest(b"new receipt"))
        self.policy.update(commit="d" * 40, root="next-root")
        self.rpc.update(root="next-root", rootContent=digest(b"root"), snapshot=digest(b"snapshot"))
        new = self.projection()
        result = parse(encode(delta(old, new)))
        self.assertEqual(result["occurrences"], [])
        self.assertEqual(result["sourceEdits"], [])
        self.assertEqual([row["key"] for row in result["origins"]], [["reader", "a", "test"], ["registration"]])
        self.assertFalse(result["nodes"]["added"] or result["nodes"]["removed"])
        self.assertEqual(result["before"]["graphSha256"], old.capture["graphSha256"])
        self.assertEqual(result["after"]["graphSha256"], new.capture["graphSha256"])
        self.assertEqual(encode(result), encode(delta(old, self.projection())))

    def test_delta_tracks_repeated_and_reordered_occurrences(self):
        old = self.projection()
        self.step.update(id="next-reader", content=digest(b"changed"))
        reads = self.step["reads"]
        reads[1], reads[2] = reads[2], reads[1]
        reordered = self.projection()
        change, = delta(old, reordered)["occurrences"]
        self.assertEqual(change["moved"], [[3, 4], [4, 3]])
        self.assertFalse(change["changed"] or change["added"] or change["removed"] or change["crossingChanges"])
        reads.pop(2)
        self.step.update(id="missing-copy", content=digest(b"missing copy"))
        fewer = self.projection()
        change, = delta(old, fewer)["occurrences"]
        self.assertEqual(change["removed"], [[3, ("read", ("reader", "a", "test"), ("source", "a"))]])
        self.assertFalse(change["added"] or change["changed"] or change["crossingChanges"])
        reverse, = delta(fewer, old)["occurrences"]
        self.assertEqual(reverse["added"], change["removed"])
        self.assertFalse(reverse["removed"])

    def test_delta_distinguishes_source_edits_and_changed_crossings(self):
        old = self.projection()
        self.step.update(id="alternate", content=digest(b"alternate"))
        self.step["reads"][-1] = dict(kind="blob", path="docs/absent", mode="", gitBlob="")
        change, = delta(old, self.projection())["occurrences"]
        self.assertEqual(change["crossingChanges"], [[5, 5, ["corpus/"], ["docs/"]]])
        self.assertEqual([(row["before"], row["after"]) for row in change["changed"]], [(5, 5)])
        self.assertEqual(change["changed"][0]["replacement"][0], "miss")
        self.assertEqual(change["sourceEdits"], [])
        previous = self.projection()
        self.rpc["entries"][0].update(mode="100755", source="new-id", sourceContent=digest(b"new source"))
        self.step.update(id="new-mode", content=digest(b"new mode"))
        for read in self.step["reads"][:2]:
            read["mode"] = "100755"
        self.step["outputs"][0]["content"] = digest(b"new output")
        updated = delta(previous, self.projection())
        change, = updated["occurrences"]
        self.assertEqual([(row["before"], row["after"]) for row in change["changed"]],
                         [(1, 1), (2, 2), (3, 3), (6, 6)])
        self.assertEqual(change["changed"][-1]["bindings"], [("object", "output")])
        self.assertIsNone(change["changed"][-1]["replacement"])
        self.assertEqual(change["sourceEdits"], ["a"])
        self.assertEqual(updated["sourceEdits"], ["a"])
        self.assertIn(("object", "output"), updated["nodes"]["changed"])

    def test_delta_preserves_whole_reader_additions_and_crossings(self):
        old = self.projection()
        self.rpc["entries"][0]["steps"] = []
        new = self.projection()
        change, = delta(old, new)["occurrences"]
        self.assertIsNone(change["after"])
        self.assertEqual([i for i, _ in change["removed"]], list(range(7)))
        self.assertEqual(change["crossingChanges"][-1], [5, None, ["corpus/"], []])
        reverse, = delta(new, old)["occurrences"]
        self.assertIsNone(reverse["before"])
        self.assertEqual(reverse["added"], change["removed"])
        self.assertEqual(reverse["crossingChanges"][-1], [None, 5, [], ["corpus/"]])

    def test_delta_aligns_link_and_runtime_origins_by_observed_positions(self):
        artifact = dict(sha256=self.sha, traceSha256=self.sha)
        inputs = ["x", "x"]
        image = dict(exe="app", sha256=self.sha, artifactHashes={"app": artifact, "x": artifact},
                     jobs=[dict(path="app", inputs=inputs)], objects=[], modules=[], unselectedModules=[])
        events = [dict(index=0, operation="start", process=-1, target="artifact:app", content=self.sha)]

        def observe():
            self.policy["runtimeTrace"] = dict(root="root", events=events, sha256=digest(encode(events)))
            return self.projection({"image": image})

        old = observe()
        inputs.pop()
        events.append(dict(index=1, operation="load", process=0, target="artifact:x", content=self.sha))
        result = delta(old, observe())
        link, runtime = result["occurrences"]
        self.assertEqual(link["key"], ("image", "app"))
        self.assertEqual(link["removed"], [[2, ("link-input", ("artifact", "app"), ("artifact", "x"))]])
        self.assertEqual(runtime["key"], ("runtime",))
        self.assertEqual(runtime["added"], [[1, ("load", ("process", "0"), ("artifact", "x"))]])
        self.assertFalse(runtime["removed"] or runtime["changed"] or result["sourceEdits"])

    def test_crossing_aliases_cannot_look_like_unrelated_misses(self):
        miss = dict(kind="blob", path="Docs/ignored", mode="", gitBlob="")
        walk = dict(kind="walk", prefix="PROJECTS/", filter="**", digest=digest(b""))
        for reads in ([miss], [walk], [dict(walk, prefix="A/")],
                      [dict(miss, path="missing/file"), dict(walk, prefix="Missing/")]):
            self.step["reads"] = reads
            with self.subTest(reads=reads), self.assertRaisesRegex(ValueError, "aliased path"):
                generation(self.policy, self.rpc, {}, {})

    def test_absence_is_a_dependency_of_the_filtered_view(self):
        miss = dict(kind="blob", path="b", mode="", gitBlob="")
        self.step["reads"] = [miss, miss.copy(), dict(miss, path="docs/nested/x")]
        raw, summary = generation(self.policy, self.rpc, {}, {})
        graph = parse(raw)
        edges = graph["observations"][self.step["content"]]
        self.assertEqual(edges[2:], [["miss", "reader:reader", "absent:b"]] * 2 +
                         [["miss", "reader:reader", "absent:docs/nested/x"],
                          ["output", "reader:reader", "object:output"]])
        self.assertEqual(graph["crossings"], [[self.step["content"], 4, "docs/"]])
        self.assertNotIn("source:b", graph["nodes"])
        for altered in (dict(miss, path="a"), dict(miss, path="A"), dict(miss, path="../b"),
                        dict(miss, mode="100644"), dict(miss, gitBlob="1" * 40),
                        dict(miss, path="a", mode="100644", gitBlob="1" * 40),
                        dict(kind="blob", path="b")):
            self.step["reads"][0] = altered
            with self.subTest(altered=altered), self.assertRaises(ValueError):
                generation(self.policy, self.rpc, {}, {})
        # Adding the file must invalidate every old negative occurrence.
        self.step["reads"][0] = miss
        self.rpc["entries"].append(dict(self.rpc["entries"][0], path="b", steps=[]))
        self.policy["files"] += 1
        with self.assertRaisesRegex(ValueError, "present source"):
            generation(self.policy, self.rpc, {}, {})
        self.step["reads"][:2] = [dict(miss, mode="100644", gitBlob="c" * 40)] * 2
        _, new = generation(self.policy, self.rpc, {}, {})
        self.assertNotEqual(summary["sha256"], new["sha256"])
        self.rpc["entries"].pop()
        self.policy["files"] -= 1
        with self.assertRaisesRegex(ValueError, "missing endpoint"):
            generation(self.policy, self.rpc, {}, {})

    def test_misses_share_spelling_but_do_not_occupy_git_leaves(self):
        entries = self.rpc["entries"]
        entries.extend([dict(entries[0], path="d/file", steps=[], mode="100755", source="file-id"),
                        dict(entries[0], path="lean-toolchain", steps=[], mode="120000", source="link-id")])
        self.policy["files"] = len(entries)
        paths = ["lean-toolchain", "d", "a/child", "missing", "missing/child"]
        misses = [dict(kind="blob", path=p, mode="", gitBlob="") for p in paths]
        hit = dict(kind="blob", path="d/file", mode="100755", gitBlob="c" * 40)
        self.step["reads"] = misses + [hit]
        graph = parse(generation(self.policy, self.rpc, {}, {})[0])
        self.assertEqual(graph["nodes"]["source:lean-toolchain"]["mode"], "120000")
        self.assertEqual(graph["observations"][self.step["content"]][2:-1],
                         [["miss", "reader:reader", "absent:" + p] for p in paths] +
                         [["read", "reader:reader", "source:d/file"]])

        report = dict(leanVersion="v", entries=[dict(r, level="bytes", exactWrite=False) for r in entries])
        ids = {r["source"]: r["sourceContent"] for r in entries}
        ids[self.step["id"]] = self.step["content"]
        items, _ = inventory(report, {r["path"]: b"" for r in entries}, {}, [], [], ids, None)
        reader = items[key_of("a", "buildDependency", "reader test")]
        self.assertEqual(reader["deps"], [root_key("d/file")])
        self.assertEqual(reader["details"]["reads"], misses + [hit])

        for invalid in (dict(hit, path="lean-toolchain", mode="120000"),
                        dict(hit, path="lean-toolchain"), dict(misses[0], path="D"),
                        dict(misses[0], path="Missing/sibling"), dict(misses[0], path="A/child")):
            self.step["reads"] = misses + [invalid]
            with self.subTest(invalid=invalid), self.assertRaises(ValueError):
                generation(self.policy, self.rpc, {}, {})
        self.step["reads"] = misses
        entries[-1]["mode"] = "100644"
        with self.assertRaisesRegex(ValueError, "present source"):
            generation(self.policy, self.rpc, {}, {})

    def test_roles(self):
        paths = ["a", "b", "c", "d", "e", "f", "g", "h"]
        self.rpc["entries"].extend(dict(self.rpc["entries"][0], path=p, source=p, steps=[]) for p in paths[1:])
        self.policy["files"] = len(paths)
        files = dict.fromkeys(paths, ("100644", "c" * 40))
        sources = dict.fromkeys(paths, b"pinned")
        evidence = dict(path="b", sha256=self.sha)
        labels = ["catalog-only", "contract", "fixture", "generated", "authored", "oracle", "tool", "vendored"]
        records = {p: dict(mode="100644", sha256=self.sha, roles=[label], basis={label: evidence.copy()})
                   for p, label in zip(paths, labels, strict=True)}
        records["d"]["basis"]["generated"].update(producer="g", inputs=["e", "e"])
        manifest = dict(schema=1, configurationSha256=digest(encode(self.policy)), sources=records,
                        release=["d", "e", "g"], products=[])
        policy = dict(self.policy, sourceRoles=manifest)
        pin = digest(encode(manifest))
        check_roles(policy, files, sources, pin)
        raw, summary = generation(policy, self.rpc, {}, {}, pin)
        graph = parse(raw)
        self.assertEqual(summary["roles"], dict.fromkeys(ROLES, 1))
        self.assertFalse(summary["releaseComplete"])
        self.assertEqual(summary["roleAuthoritySha256"], pin)
        self.assertEqual(graph["observations"][pin],
                         [["declared-generator", "source:d", "source:g"]] +
                         [["declared-input", "source:d", "source:e"]] * 2)
        check_projection(policy, graph, summary, pin)
        graph["observations"][pin].pop()
        with self.assertRaisesRegex(ValueError, "occurrences"):
            check_projection(policy, graph, summary, pin)
        for changed, supplied in ((policy, None), (self.policy, pin), (policy, "f" * 64),
                                  (dict(policy, tree="d" * 40), pin),
                                  (dict(policy, toolHashes=[digest(b"new")]), pin)):
            with self.subTest(supplied=supplied), self.assertRaises(ValueError):
                check_roles(changed, files, sources, supplied)
        with self.assertRaisesRegex(ValueError, "stale source"):
            check_roles(policy, files, dict(sources, e=b"other"), pin)
        with self.assertRaisesRegex(ValueError, "pin mismatch"):
            generation(dict(policy, sourceRoles=dict(manifest, release=paths[1:])), self.rpc, {}, {}, pin)
        for change in (dict(roles=["unknown"]), dict(roles=["tool", "tool"]), dict(roles=[]),
                       dict(mode="100755"), dict(sha256="0" * 64), dict(basis="signed manifest"),
                       dict(basis=dict(authored=dict(evidence, path="missing"))),
                       dict(basis=dict(authored=dict(evidence, sha256="0" * 64)))):
            altered = dict(manifest, sources=dict(records, e=dict(records["e"], **change)))
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_roles(dict(policy, sourceRoles=altered), files, sources, digest(encode(altered)))
        for change in (dict(release=paths), dict(release=["d", "g"]), dict(release=["d", "e"]),
                       dict(release=["d", "d"]), dict(sources={}), dict(schema=True)):
            altered = dict(manifest, **change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_roles(dict(policy, sourceRoles=altered), files, sources, digest(encode(altered)))
        for change in (dict(producer="e"), dict(producer="missing"), dict(inputs=["d"]), dict(inputs=["A"])):
            altered = deepcopy(manifest)
            altered["sources"]["d"]["basis"]["generated"].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                check_roles(dict(policy, sourceRoles=altered), files, sources, digest(encode(altered)))
        for relation in ("compiled-from", "include", "embedded", "build-recorder", "stages"):
            with self.subTest(relation=relation), self.assertRaisesRegex(ValueError, "release scope"):
                check_live(manifest, {pin: [[relation, "artifact:o", "source:a"]]})

    def test_paths_and_ends(self):
        for paths in (["a", "A/b"], ["a", "a/b"], ["A/x", "a/y"], ["d/../a"], ["u."],
                      ["NUL.txt"], ["x:stream"], ["a", "a"], ["a//b"], ["a\\b"]):
            with self.subTest(paths=paths), self.assertRaises(ValueError):
                _paths(paths)
        with self.assertRaisesRegex(ValueError, "tool or root"):
            generation(self.policy, dict(self.rpc, toolHashes=["0" * 64]), {}, {})
        self.step["reads"][0]["path"] = "missing"
        with self.assertRaisesRegex(ValueError, "endpoint"):
            generation(self.policy, self.rpc, {}, {})

    def test_runtime(self):
        def graph():
            g = Graph()
            g.node("artifact", "app", self.sha)
            g.node("source", "x", self.sha)
            return g

        events = [dict(index=i, operation=op, process=p, target=t, content=self.sha)
                  for i, (op, p, t) in enumerate([("start", -1, "artifact:app"),
                                                  ("start", 0, "artifact:app"),
                                                  ("load", 1, "artifact:app"),
                                                  ("stages", 1, "source:x")])]
        pin = digest(encode(events))
        g = graph()
        g.runtime(events, pin)
        self.assertEqual([x[0] for x in g.events[pin]], ["runs", "launch", "runs", "load", "stages"])
        with self.assertRaises(ValueError):
            g.runtime(events, pin)
        for change in (dict(index=0), dict(index=True), dict(process=2), dict(target="source:x"),
                       dict(content="0" * 64), dict(operation="unknown")):
            altered = deepcopy(events)
            altered[1].update(change)
            with self.subTest(change=change), self.assertRaises(ValueError):
                graph().runtime(altered, digest(encode(altered)))
        with self.assertRaises(ValueError):
            graph().runtime(events[:-1], pin)
        with self.assertRaises(ValueError):
            g.edge(pin, 0, "stages", "process:" + pin + "/1", "source:x")
        with self.assertRaises(ValueError):
            g.node("artifact", "app", "0" * 64)

    def selected_build(self):
        paths = ["a", "lakefile.lean", "lean-toolchain"]
        for path in paths[1:]:
            self.rpc["entries"].append(dict(self.rpc["entries"][0], path=path, source="id:" + path, steps=[]))
        self.policy["files"] = len(paths)
        artifact = dict(sha256=self.sha, traceSha256=self.sha)
        member = dict(module="M", generatedC=dict(path="ir/M.c"), objectCandidates=[dict(object="ir/M.o")])
        image = dict(exe="app", sha256=self.sha, jobs=[], objects=[], modules=[member], unselectedModules=[],
                     artifactHashes={k: artifact for k in ("app", "ir/M.c", "ir/M.o")})
        expected = {"a": dict(module="M", compilerInputs=[])}
        return paths, image, expected

    def test_selected_build_inputs(self):
        paths, image, expected = self.selected_build()
        evidence = dict(path="a", sha256=self.sha)
        origin = digest(encode(["image", image]))
        for excluded in [None, *paths[1:]]:
            records = {}
            for path in paths:
                label = "catalog-only" if path == excluded else "authored"
                records[path] = dict(mode="100644", sha256=self.sha, roles=[label], basis={label: evidence})
            manifest = dict(schema=1, configurationSha256=digest(encode(self.policy)), products=[],
                            release=[p for p in paths if p != excluded], sources=records)
            policy = dict(self.policy, sourceRoles=manifest)
            args = (policy, self.rpc, {"image": image}, expected, digest(encode(manifest)))
            if excluded:
                with self.subTest(excluded=excluded), self.assertRaisesRegex(ValueError, "outside release scope"):
                    generation(*args)
            else:
                raw, summary = generation(*args)
                self.assertFalse(summary["releaseComplete"])
                self.assertEqual(parse(raw)["observations"][origin][-3:], [
                    ["compiled-from", "artifact:ir/M.c", "source:a"],
                    ["build-config", "artifact:ir/M.c", "source:lakefile.lean"],
                    ["toolchain-pin", "artifact:ir/M.c", "source:lean-toolchain"]])

    def test_compiler_walk_occurrences(self):
        _, image, expected = self.selected_build()
        self.step["plugin"] = "elaborator:lean-compiler-syntax"
        self.step["reads"].append(dict(self.step["reads"][-1]))
        expected["a"]["compilerInputs"] = [("Walk", 0, ["corpus/", []])] * 2
        args = (self.policy, self.rpc, {"image": image}, expected)
        raw, summary = generation(*args)
        origin = digest(encode(["image", image]))
        graph = parse(raw)
        rows = graph["observations"][origin]
        self.assertEqual(rows[-2:], [["compiler-walk", "artifact:ir/M.c", "directory:**/corpus/"]] * 2)
        self.assertEqual(graph["crossings"][-2:], [[origin, i, "corpus/"] for i in range(len(rows)-2, len(rows))])
        doc = dict(policy=self.policy, policySha256=digest(encode(self.policy)), ownership=summary,
                   snapshot=self.rpc["snapshot"], root=self.rpc["root"], toolHashes=self.rpc["toolHashes"])
        self.assertEqual(checked_ingest(raw, doc, self.rpc), graph)
        graph["crossings"].pop()
        doc["ownership"] = dict(summary, sha256=digest(encode(graph)), crossingEdges=summary["crossingEdges"] - 1)
        with self.assertRaisesRegex(ValueError, "different exclusion crossings"):
            checked_ingest(encode(graph), doc, self.rpc)
        old = parse(generation(*args, historical_inputs=True)[0])
        self.assertEqual(old["observations"][origin][-1], ["compiled-from", "artifact:ir/M.c", "source:a"])
        self.step["reads"].pop()
        with self.assertRaisesRegex(ValueError, "unobserved compiler directory"):
            generation(*args)
        self.rpc["entries"].append(dict(self.rpc["entries"][0], path="assets/b", source="b", steps=[]))
        self.policy["files"] += 1
        expected["a"]["compilerInputs"] = [("Walk", 0, ["assets/", []])]
        with self.assertRaisesRegex(ValueError, "stale compiler directory"):
            generation(*args)

    def test_build(self):
        artifact = dict(sha256=self.sha, traceSha256=self.sha)
        native = dict(path="a", mode="100644", sha256=self.sha)
        header = dict(path="ext/h", sha256=self.sha)
        build = dict(gitInputs={"a": native}, inputs=[native, header, header], recorderPath="a", recorderSha256=self.sha,
                     systemInputs={"ext/h": self.sha}, compiler=dict(path="cc", sha256=self.sha))
        obj = dict(artifact, nativeSource=native, nativeCompilation=build)
        image = dict(exe="app", sha256=self.sha, artifactHashes={"app": artifact, "obj": obj},
                     jobs=[dict(path="app", inputs=["obj"])], objects=[dict(object="obj")],
                     modules=[], unselectedModules=[])
        events = [dict(index=0, operation="start", process=-1, target="artifact:app", content=self.sha)]
        self.policy["runtimeTrace"] = dict(root="root", events=events, sha256=digest(encode(events)))
        raw, summary = generation(self.policy, self.rpc, {"image": image}, {})
        self.assertTrue(summary["runtimeTracePinned"])
        self.assertFalse(any(row[0] in ("build-config", "toolchain-pin")
                             for group in parse(raw)["observations"].values() for row in group))
        doc = dict(policy=self.policy, policySha256=digest(encode(self.policy)), ownership=summary,
                   snapshot=self.rpc["snapshot"], root=self.rpc["root"], toolHashes=self.rpc["toolHashes"])
        self.assertEqual(checked_ingest(raw, doc, self.rpc), parse(raw))
        other = dict(image, exe="APP", artifactHashes={"APP": artifact, "obj": obj},
                     jobs=[dict(path="APP", inputs=["obj"])])
        with self.assertRaisesRegex(ValueError, "aliased path"):
            generation(self.policy, self.rpc, {"image": image, "other": other}, {})
        self.assertEqual(2, sum(row[0] == "system-include"
                                for group in parse(raw)["observations"].values() for row in group))
        self.assertTrue(any(row == ["compiled-from", "artifact:obj", "source:a"]
                            for group in parse(raw)["observations"].values() for row in group))
        self.assertTrue(any(row == ["build-recorder", "artifact:obj", "source:a"]
                            for group in parse(raw)["observations"].values() for row in group))
        self.rpc["entries"].append(dict(self.rpc["entries"][0], path="h", source="h-id", steps=[]))
        self.policy["files"] += 1
        build.update(cwd="checkout", gitInputs=dict(build["gitInputs"], h=dict(native, path="h")))
        build["inputs"].extend([dict(path="checkout/h", sha256=self.sha)] * 2)
        evidence = dict(path="a", sha256=self.sha)
        recorder = dict(mode="100644", sha256=self.sha, roles=["authored", "tool"],
                        basis=dict(authored=evidence, tool=evidence))
        included = dict(mode="100644", sha256=self.sha, roles=["catalog-only"], basis={"catalog-only": evidence})
        manifest = dict(schema=1, configurationSha256=digest(encode(self.policy)), products=[],
                        release=["a"], sources=dict(a=recorder, h=included))
        policy = dict(self.policy, sourceRoles=manifest)

        def classified():
            return generation(policy, self.rpc, {"image": image}, {}, digest(encode(manifest)))

        with self.assertRaisesRegex(ValueError, "include outside release"):
            classified()
        included.update(roles=["vendored"], basis=dict(vendored=evidence))
        manifest["release"].append("h")
        raw, _ = classified()
        self.assertEqual(sum(row[0] == "include" for group in parse(raw)["observations"].values()
                             for row in group), 2)
        recorder.update(roles=["authored"], basis=dict(authored=evidence))
        with self.assertRaisesRegex(ValueError, "recorder lacks tool role"):
            classified()
        native["sha256"] = "0" * 64
        with self.assertRaisesRegex(ValueError, "stale compilation"):
            generation(self.policy, self.rpc, {"image": image}, {})


if __name__ == "__main__":
    unittest.main()
