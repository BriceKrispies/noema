"""Runtime observation controls. Live probe launches only a disposable Python tree."""
from contextlib import closing
from copy import deepcopy
import os
from pathlib import Path
import runpy
import sqlite3
import sys
import tempfile
import unittest

from inventory_audit import encode, parse
from inventory_compare import link_pins, runtime_images
from inventory_ownership import Graph, checked_ingest, generation
from inventory_receipts import _data_parts
from inventory_runtime import argument, invocation, replay
from inventory_runtime_win import _Temp, committed_store
from inventory_store import digest, snapshot_hash, string


def _seal(body):
    return dict(body, sha256=digest(encode(body)))


class Runtime(unittest.TestCase):
    def setUp(self):
        self.exe, self.worker, self.lib, self.data = map(argument, ["exe", "worker", "lib", "data"])
        self.policy = dict(root="test", repositoryPath=r"C:\repo", commit="c" * 40,
                           tools=dict(executable=self.exe), toolHashes=[self.exe, self.worker, self.data],
                           checker={"inventory_runtime_win.py": self.exe}, observers=dict(python=self.worker))
        db, exe = r"C:\out\store.db", r"C:\bin\noema.exe"
        args = invocation(exe, db, self.policy["repositoryPath"], self.policy["commit"])
        folder = r"C:\out\temp\stage"
        files = {"worker.exe": self.worker, "lib.dll": self.lib, "input.c": self.data}
        start = dict(index=0, operation="start", pid=10, parent=-1, path=exe, sha256=self.exe,
                     argv=list(map(argument, args)), cwd=r"C:\bin", environment=self.lib, stage=None)
        worker = dict(start, index=1, pid=20, parent=0, path=folder + r"\worker.exe", sha256=self.worker,
                      argv=[argument("input.c")], cwd=folder, stage=dict(created=list(files), files=files))
        events = [start, worker, dict(index=2, operation="load", pid=20,
                                     path=folder + r"\lib.dll", sha256=self.lib),
                  dict(start, index=3, pid=30, parent=1),
                  dict(index=4, operation="exit", pid=30, code=17),
                  dict(index=5, operation="exit", pid=20, code=0),
                  dict(index=6, operation="exit", pid=10, code=0)]
        self.body = dict(schema=2, root="test", db=db, temporary=r"C:\out\temp",
                         observer=dict(module=self.exe, python=self.worker, psutil=self.data),
                         recipes={self.worker: [[name, sha] for name, sha in files.items()]},
                         accounting=dict(total=3, active=0), events=events)

    def test_projection(self):
        graph = Graph()
        graph.node("source", "fixture", self.lib, sha256=self.data)
        summary = replay(graph, _seal(self.body), self.policy)
        self.assertEqual((summary["processes"], summary["staged"], summary["mapped"]), (3, 3, 2))
        self.assertEqual(summary["failures"], {"3": 17})
        self.assertEqual(summary["registrationsWithoutDigestSighting"], [2])
        self.assertEqual(summary["registrationDigestSightings"], [[0, [0, 3]], [1, [1]]])
        self.assertFalse(summary["selectedImageOccurrences"])
        self.assertIsNone(summary["selectedImagesWithoutMapping"])
        self.assertEqual([i for i, _ in summary["unrecognizedImageOccurrences"]], [0, 1, 2, 3])
        self.assertEqual(len(summary["unobservedReads"]), 1)
        self.assertFalse(summary["complete"])
        relations = [e[0] for e in next(iter(graph.events.values()))]
        self.assertIn("same-sha256", relations)
        self.assertIn("named-in-argv", relations)

    def installed(self):
        # Use real startup/selection validation on the existing synthetic
        # linker records, including an archive offer and a wrapper provider.
        fixture = runpy.run_path(str(Path(__file__).with_name("test-inventory-native.py")))["DeploymentSelection"]()
        fixture.setUp()
        subject = dict(subjectDirectory=argument(r"C:\bin"), subjectInstallation=argument("installation"))
        store = dict(foundation=self.lib, snapshot=self.worker, rootContent=self.data)
        body = dict(deepcopy(self.body), schema=4, store=store, subject=subject, staging="creation-ids-v1")
        body["events"][1]["stage"]["creationIds"] = [2, 3, 4]
        body["events"][1]["creationId"] = 2
        body["events"][2]["creationId"] = 3
        body["events"][3].update(path=r"C:\bin\noema-lean-index.exe", sha256=self.data,
                                 argv=[argument("noema-lean-index.exe")])
        body["events"].insert(4, dict(operation="load", pid=20, path=r"C:\bin\noema-lean-index.exe",
                                      sha256=self.data))
        for index, row in enumerate(body["events"]):
            row["index"] = index
        images, expected = {}, {}
        for name, sha, module in [("noema.exe", self.exe, "NoemaDist.Main"),
                                  ("noema-lean-index.exe", self.data, "LeanElab.Exporter")]:
            raw = encode(fixture.report).decode().replace("NoemaDist.Main", module)
            raw = raw.replace("NoemaDist/Main", module.replace(".", "/"))
            image = parse(raw.replace("NoemaDist_Main", module.replace(".", "_")))
            exe = "bin/" + name
            image.update(exe=exe, sha256=sha, unselectedModules=[])
            image["jobs"][0]["path"] = exe
            names = [exe, fixture.ARCHIVE, *(r["object"] for r in image["objects"])]
            for member in image["modules"]:
                unit = member["module"] + ".c"
                names.append(unit)
                member["generatedC"] = dict(path=unit)
                expected[member["module"] + ".lean"] = dict(module=member["module"], compilerInputs=[])
            rows = {n: dict(sha256=argument(n), traceSha256=self.lib) for n in names}
            rows[exe]["sha256"] = sha
            rows[fixture.WRAPPER].update(nativeSource=dict(path="wrapper.c", mode="100644", sha256=self.lib),
                nativeCompilation=dict(recorderPath="record.py", recorderSha256=self.lib,
                                       compiler=dict(path="cc", sha256=self.worker), inputs=[{}]))
            image["artifactHashes"] = rows
            images["lake-image/" + name] = image
        paths = sorted([*expected, "wrapper.c", "record.py", "lakefile.lean", "lean-toolchain"])
        policy = dict(self.policy, tree="d" * 40, files=len(paths), foundation=store["foundation"],
                      observers=dict(self.policy["observers"], **subject, **link_pins(images)),
                      target=dict(system="Windows"), sourceRoles=None, exclusions=["docs/", "corpus/", "projects/"])
        rpc = dict(toolHashes=policy["toolHashes"], root=policy["root"], rootContent=store["rootContent"],
                   snapshot=store["snapshot"], revision=2, tool="worker", toolContent=self.worker,
                   entries=[dict(path=p, source="id:" + p, sourceContent=argument(p), gitBlob="c" * 40,
                                 mode="100644", sha256=self.lib, steps=[]) for p in paths])
        return body, policy, rpc, images, expected

    def test_selected_images_are_location_and_generation_bound(self):
        body, policy, rpc, images, expected = self.installed()
        policy["runtimeTrace"] = trace = _seal(body)
        raw, summary = generation(policy, rpc, images, expected)
        graph = parse(raw)
        evidence = summary["runtimeObservation"]
        key = "artifact:bin/noema-lean-index.exe"
        label = "lake-image/noema-lean-index.exe"
        origin = digest(encode([label, images[label]]))
        self.assertEqual(evidence["selectedImageOccurrences"][1:], [[i, origin, key] for i in (3, 4)])
        self.assertEqual([i for i, _ in evidence["unrecognizedImageOccurrences"]], [1, 2])
        self.assertFalse(evidence["complete"] or evidence["parentAuthorizationVerified"])
        self.assertEqual(evidence["registrationDigestSightings"], [[0, [0]], [1, [1]], [2, [3, 4]]])
        edges = graph["observations"][trace["sha256"]]
        self.assertEqual([r for r in edges if r[0] == "selected-image" and r[2] == key],
                         [["selected-image", "artifact:runtime/" + trace["sha256"] + "/" + str(i), key]
                          for i in (3, 4)])
        doc = dict(policy=policy, policySha256=digest(encode(policy)), ownership=summary,
                   root=rpc["root"], snapshot=rpc["snapshot"], toolHashes=rpc["toolHashes"])
        with tempfile.TemporaryDirectory() as tmp:
            path = Path(tmp) / "link-images.json"
            path.write_bytes(encode(images))
            links = runtime_images(path.parent, policy)
            self.assertEqual(checked_ingest(raw, doc, rpc, runtime_images=links), graph)
            path.write_bytes(encode({}))
            with self.assertRaisesRegex(ValueError, "unbound link evidence"):
                runtime_images(path.parent, policy)
        with self.assertRaisesRegex(ValueError, "unbound runtime link evidence"):
            checked_ingest(raw, doc, rpc)
        changed = deepcopy(graph)
        changed["nodes"][key]["trace"] = self.data
        with self.assertRaisesRegex(ValueError, "different runtime link image"):
            checked_ingest(encode(changed), dict(doc, ownership=dict(summary, sha256=digest(encode(changed)))),
                           rpc, runtime_images=images)
        forged = dict(summary, runtimeObservation=dict(evidence, parentAuthorizationVerified=True))
        with self.assertRaisesRegex(ValueError, "different runtime projection"):
            checked_ingest(raw, dict(doc, ownership=forged), rpc, runtime_images=images)
        # The graph and its counts are attacker-controlled in this probe.
        for pin, relation in [(trace["sha256"], "selected-image"), (origin, "selected-provider")]:
            changed = deepcopy(graph)
            rows = changed["observations"][pin]
            rows.remove(next(r for r in rows if r[0] == relation))
            data = encode(changed)
            changed_doc = dict(doc, ownership=dict(summary, sha256=digest(data), occurrences=summary["occurrences"]-1))
            with self.assertRaisesRegex(ValueError, "different runtime"):
                checked_ingest(data, changed_doc, rpc, runtime_images=images)
        # No relation in the link observation may consume or manufacture
        # a runtime occurrence, even if selection rows are left untouched.
        occurrence = "artifact:runtime/" + trace["sha256"] + "/1"
        for edge in (["link-input", key, occurrence], ["generated-from", occurrence, key]):
            changed = deepcopy(graph)
            changed["observations"][origin].append(edge)
            data = encode(changed)
            changed_doc = dict(doc, ownership=dict(summary, sha256=digest(data), occurrences=summary["occurrences"]+1))
            with self.subTest(edge=edge), self.assertRaisesRegex(ValueError, "runtime occurrence in build"):
                checked_ingest(data, changed_doc, rpc, runtime_images=images)

    def test_private_image_requires_the_observed_creation(self):
        body, policy, rpc, images, expected = self.installed()
        for mutate in (
                lambda b: b.pop("staging"),
                lambda b: b["events"][1]["stage"].pop("creationIds"),
                lambda b: b["events"][1]["stage"].update(creationIds=[2, 3, 3]),
                lambda b: b["events"][1]["stage"].update(creationIds=[2, 4, 3]),
                lambda b: b["events"][1]["stage"].update(creationIds=[True, 3, 4]),
                lambda b: b["events"][1].pop("creationId"),
                lambda b: b["events"][2].pop("creationId"),
                lambda b: b["events"][2].update(creationId=True),
                # Replaced between start and load. No second launch or
                # walk is needed to invalidate the mapping.
                lambda b: b["events"][2].update(creationId=8)):
            changed = deepcopy(body)
            mutate(changed)
            with self.subTest(mutate=mutate), self.assertRaises(ValueError):
                generation(dict(policy, runtimeTrace=_seal(changed)), rpc, images, expected)

    def test_unknown_launch_and_replaced_selected_image(self):
        body, policy, rpc, images, expected = self.installed()

        def observed(changed):
            return generation(dict(policy, runtimeTrace=_seal(changed)), rpc, images, expected)[1]["runtimeObservation"]

        for field in body["subject"]:
            with self.subTest(field=field), self.assertRaisesRegex(ValueError, "different runtime installation"):
                observed(dict(body, subject=dict(body["subject"], **{field: self.lib})))
        # A start with the worker's digest must satisfy its staging recipe
        # before the selected-image comparison. Check both refusals separately.
        changed = deepcopy(body)
        changed["events"][3]["sha256"] = self.worker
        with self.assertRaisesRegex(ValueError, "changed staging order or payload"):
            observed(changed)
        replacement = argument("replacement-image")
        self.assertNotIn(replacement, body["recipes"])
        for i in (3, 4):
            changed = deepcopy(body)
            changed["events"][i]["sha256"] = replacement
            with self.subTest(event=i), self.assertRaisesRegex(ValueError, "loaded bytes differ from selected image"):
                observed(changed)
        changed = deepcopy(body)
        changed["events"][3]["path"] = r"C:\other\noema-lean-index.exe"
        changed["events"][4]["path"] = r"C:\bin\unrelated.dll"
        summary = observed(changed)
        self.assertEqual([r[0] for r in summary["selectedImageOccurrences"]], [0])
        self.assertEqual(summary["unrecognizedImageOccurrences"][-2:],
                         [[3, "different image location"], [4, "no selected image"]])
        self.assertEqual(summary["selectedImagesWithoutMapping"], ["artifact:bin/noema-lean-index.exe"])
        self.assertIn([2, [3, 4]], summary["registrationDigestSightings"])
        legacy = dict(body, schema=3)
        del legacy["subject"]
        self.assertFalse(observed(legacy)["selectedImageOccurrences"])
        # A different live parent is a different observation. Recognizing
        # the executable must never imply authorization of the parent.
        reparented = deepcopy(body)
        reparented["events"][3]["parent"] = 0
        self.assertFalse(observed(reparented)["parentAuthorizationVerified"])

    def test_traced_store(self):
        # A second root present in the listing is not the repository head.
        def value(name, fields):
            return b"\x0e\x07" + string(name) + b"\0" + b"".join(_data_parts((name, 0, fields)))

        tree = "c" * 40
        root, other = (f"ingest.root:repo:{tree}:{sha}" for sha in (self.exe, self.worker))
        stored = {"ingest.head:repo": value("ingest.Head", [root])}
        for key in (root, other):
            stored[key] = value("ingest.Root", ["repo", "", tree, "census", "ingest.tool:" + key[-64:], []])
        rows = sorted((name, digest(raw)) for name, raw in stored.items())
        base, expected = snapshot_hash([]), snapshot_hash(rows)
        with tempfile.TemporaryDirectory() as d:
            path = Path(d) / "store.db"
            with closing(sqlite3.connect(path)) as db:
                db.executescript("""
                    CREATE TABLE meta(key,value);
                    INSERT INTO meta VALUES('schema_version','3');
                    CREATE TABLE branches(name,rev);
                    INSERT INTO branches VALUES('main',2);
                    CREATE TABLE objects(content_id,kind,bytes);
                    CREATE TABLE revisions(id,parents,snapshot_id);
                    CREATE TABLE revision_edits(rev,seq,op,n,obj_id,content_id);
                """)
                db.executemany("INSERT INTO objects VALUES(?,'value',?)", [
                    (digest(raw), raw.hex()) for raw in stored.values()])
                db.executemany("INSERT INTO revisions VALUES(?,?,?)",
                               [(0, "00", base), (1, "0100", base), (2, "0101", expected)])
                db.executemany("INSERT INTO revision_edits VALUES(2,?,'i',0,?,?)",
                               [(i, name, cid) for i, (name, cid) in enumerate(rows)])
                db.commit()
            self.assertEqual(committed_store(path, "repo", root),
                             dict(foundation=base, snapshot=expected, rootContent=digest(stored[root])))
            with self.assertRaisesRegex(ValueError, "wrong runtime ingest root"):
                committed_store(path, "repo", other)
            with closing(sqlite3.connect(path)) as db:
                db.execute("UPDATE objects SET bytes='00' WHERE content_id=?", (digest(stored[root]),))
                db.commit()
            with self.assertRaisesRegex(ValueError, "object content"):
                committed_store(path, "repo", root)

    def test_committed_generation(self):
        store = dict(foundation=self.lib, snapshot=self.worker, rootContent=self.data)
        body = dict(self.body, schema=3, store=store)
        policy = dict(self.policy, foundation=self.lib)
        policy["observers"]["subjectDirectory"] = argument(r"C:\bin")
        summary = replay(Graph(), _seal(body), policy, generation=store)
        self.assertEqual(summary["failures"], {"3": 17})  # failed child remains visible
        for key in store:
            changed = dict(body, store=dict(store, **{key: self.exe}))
            with self.subTest(key=key), self.assertRaisesRegex(ValueError, "authenticated generation"):
                replay(Graph(), _seal(changed), policy, generation=store)
        with self.assertRaisesRegex(ValueError, "authenticated generation"):
            replay(Graph(), _seal(body), policy)
        graph = Graph()
        body["events"][-1]["code"] = 1
        with self.assertRaisesRegex(ValueError, "runtime ingest failed"):
            replay(graph, _seal(body), policy, generation=store)
        self.assertFalse(graph.nodes or graph.events)
        body["events"][-1]["code"] = 0
        policy["observers"]["subjectDirectory"] = argument(r"C:\other")
        with self.assertRaisesRegex(ValueError, "authorized subject"):
            replay(graph, _seal(body), policy, generation=store)

    def test_controls(self):
        for mutate in (
                lambda rows: rows[2].update(path=r"C:\elsewhere\lib.dll"),
                lambda rows: rows[2].update(sha256=self.data),
                lambda rows: rows[1]["stage"]["created"].reverse(),
                lambda rows: rows[1]["stage"]["files"].pop("input.c"),
                lambda rows: rows[1].update(stage=None),
                lambda rows: rows[3].update(parent=2),
                lambda rows: rows[0]["argv"].pop(),
                lambda rows: rows[3].update(operation="registration"),
                lambda rows: rows[4].update(code=True),
                lambda rows: rows.pop()):
            body = deepcopy(self.body)
            mutate(body["events"])
            with self.subTest(control=mutate), self.assertRaises(ValueError):
                replay(Graph(), _seal(body), self.policy)
        # Remove a complete grandchild and repair the event sequence and hash.
        # The kernel's independent job accounting still sees it.
        body = deepcopy(self.body)
        del body["events"][3:5]
        for i, event in enumerate(body["events"]):
            event["index"] = i
        with self.assertRaisesRegex(ValueError, "descendant"):
            replay(Graph(), _seal(body), self.policy)
        self.body["observer"]["module"] = self.lib
        with self.assertRaisesRegex(ValueError, "observer"):
            replay(Graph(), _seal(self.body), self.policy)

    def test_failed_replay_is_atomic(self):
        graph = Graph()
        graph.node("source", "fixture", self.lib, sha256=self.data)
        original = deepcopy(vars(graph))
        for mutate in (lambda b: b["accounting"].update(total=4),
                       lambda b: b["events"][4].pop("operation"),
                       lambda b: b["events"][3].update(sha256=[]),
                       lambda b: b["events"][2].update(path="C:\\")):
            body = deepcopy(self.body)
            mutate(body)
            with self.subTest(mutate=mutate), self.assertRaises(ValueError):
                replay(graph, _seal(body), self.policy)
            self.assertEqual(vars(graph), original)

    def test_unbound_and_relocated_images(self):
        # Relabel the private root to make the original worker look external.
        # Without a recipe nothing but the launch layout binds its walk.
        body = deepcopy(self.body)
        body.update(temporary=r"C:\unrelated\temp", recipes={})
        body["events"][1]["stage"] = None
        with self.assertRaisesRegex(ValueError, "private runtime layout"):
            replay(Graph(), _seal(body), self.policy)

        for index, path, error in (
                (1, r"C:\other\worker.exe", "shadowed staged image"),
                (1, r"C:\out\temp\stage\other.exe", "private image"),
                (2, r"C:\out\temp\stage\other.dll", "private image"),
                (2, r"C:\out\temp\elsewhere\lib.dll", "private image")):
            # Keep every hash and recipe intact. Only the actual loader
            # path differs from the process's available staging evidence.
            body = deepcopy(self.body)
            body["events"][index]["path"] = path
            with self.subTest(path=path), self.assertRaisesRegex(ValueError, error):
                replay(Graph(), _seal(body), self.policy)

    def test_directory_notifications_do_not_transfer_creation_order(self):
        from pathlib import PureWindowsPath

        watcher = _Temp.__new__(_Temp)
        watcher.root, watcher.entries = PureWindowsPath(self.body["temporary"]), {}
        watcher.serial = 0
        for name in ("stage", r"stage\lib.dll", r"stage\input.c", "stage-sibling",
                     r"stage-sibling\keep"):
            watcher._notify(1, name)
        # Moving a subtree away and back emits only root rename pairs.
        # None of its descendants has a witnessed creation at its new path.
        for action, name in ((4, "stage"), (5, "moved"), (4, "moved"), (5, "stage")):
            watcher._notify(action, name)
        self.assertEqual([p.relative_to(watcher.root).as_posix() for p in watcher.entries],
                         ["stage-sibling", "stage-sibling/keep", "stage"])
        watcher._notify(1, r"stage\input.c")
        watcher._notify(1, r"stage\lib.dll")
        self.assertEqual([p.name for p in watcher.entries][-2:], ["input.c", "lib.dll"])
        ordered = list(watcher.entries)
        original = watcher.entries[ordered[-1]]
        watcher._notify(2, r"stage\lib.dll")
        watcher._notify(1, r"stage\lib.dll")
        self.assertEqual(list(watcher.entries), ordered)
        self.assertGreater(watcher.entries[ordered[-1]], original)

    def test_private_mapping_drains_notifications(self):
        watcher = _Temp.__new__(_Temp)
        watcher.root, watcher.entries, watcher.serial = Path("private"), {}, 0
        path = watcher._notify(1, "lib.dll")
        first = watcher.entries[path]

        def replace():
            watcher._notify(2, "lib.dll")
            watcher._notify(1, "lib.dll")

        watcher._drain = replace
        image = watcher.bind_image(dict(path=str(path)))
        self.assertGreater(image["creationId"], first)
        watcher._drain = lambda: watcher._notify(2, "lib.dll")
        with self.assertRaisesRegex(ValueError, "missing private image creation"):
            watcher.bind_image(dict(path=str(path)))

    @staticmethod
    def _renumber(rows):
        for i, row in enumerate(rows):
            row["index"] = i

    def _overlap(self, files, pid=30, subdir=""):
        body = deepcopy(self.body)
        rows = body["events"]
        # The first load happens after a second launch-time walk. Keep the
        # worker executable in place throughout both observations.
        rows[2], rows[3] = rows[3], rows[2]
        if not subdir:
            files = {"worker.exe": self.worker, **files, "input.c": self.data}
        rows[2].update(cwd=rows[1]["cwd"] + subdir, stage=dict(created=list(files), files=files))
        rows[3]["pid"] = pid
        self._renumber(rows)
        return body

    def test_displaced_staging(self):
        # The later walk has matching notifications and a fresh trace hash.
        # Neither the child nor its live parent may use a contradicted mapping.
        for files, pid in (({}, 30), ({}, 20), ({"lib.dll": self.data}, 20)):
            with self.subTest(files=files, pid=pid), self.assertRaisesRegex(ValueError, "stale staging"):
                replay(Graph(), _seal(self._overlap(files, pid)), self.policy)

        # A walk below a former DLL proves it became a directory, even
        # when the walk contains no files and a later load sees old bytes.
        with self.assertRaisesRegex(ValueError, "stale staging"):
            replay(Graph(), _seal(self._overlap({}, pid=20, subdir=r"\lib.dll\nested")), self.policy)

        # Seeing the original bytes again is a new observation. In between,
        # an exhaustive walk saw no file at this path.
        body = self._overlap({})
        rows = body["events"]
        rows.insert(3, dict(rows[2], pid=40, parent=2, stage=deepcopy(rows[1]["stage"])))
        rows.insert(4, dict(operation="exit", pid=40, code=0))
        body["accounting"]["total"] += 1
        self._renumber(rows)
        with self.assertRaisesRegex(ValueError, "stale staging"):
            replay(Graph(), _seal(body), self.policy)

        # Identical bytes and paths can still contradict a previous creation.
        # The DLL now follows a file that originally came after it.
        body = self._overlap({"lib.dll": self.lib}, pid=20)
        body["events"][2]["stage"]["created"] = ["worker.exe", "input.c", "lib.dll"]
        with self.assertRaisesRegex(ValueError, "stale staging"):
            replay(Graph(), _seal(body), self.policy)

    def test_same_order_replacement(self):
        # The last path is removed and recreated with the same bytes and
        # rank. Only the new notification serial distinguishes the walks.
        body = self._overlap({"lib.dll": self.lib}, pid=20)
        store = dict(foundation=self.lib, snapshot=self.worker, rootContent=self.data)
        body.update(schema=3, store=store, staging="creation-ids-v1")
        policy = dict(self.policy, foundation=self.lib)
        rows = body["events"]
        order = ["worker.exe", "input.c", "lib.dll"]
        body["recipes"][self.worker] = [[name, rows[1]["stage"]["files"][name]] for name in order]
        for i in (1, 2):
            rows[i]["stage"].update(created=order, creationIds=[2, 5, 7])
        rows[1]["creationId"] = 2
        rows[3]["creationId"] = 7
        self.assertEqual(replay(Graph(), _seal(body), policy, generation=store)["mapped"], 2)
        rows[2]["stage"]["creationIds"] = [2, 5, 9]
        rows[3]["creationId"] = 9
        with self.assertRaisesRegex(ValueError, "stale staging"):
            replay(Graph(), _seal(body), policy, generation=store)
        # The child can map its own fresh occurrence.
        rows[3]["pid"] = 30
        graph, trace = Graph(), _seal(body)
        replay(graph, trace, policy, generation=store)
        self.assertEqual([e[2] for e in graph.events[trace["sha256"]] if e[0] == "mapped"][-1],
                         "staged:" + trace["sha256"] + "/2/2")
        for ids in ([2, 5, 6], [2, 7, 9]):
            rows[2]["stage"]["creationIds"] = ids
            with self.subTest(ids=ids), self.assertRaisesRegex(ValueError, "(reused|regressed) staging creation"):
                replay(Graph(), _seal(body), policy, generation=store)

    def test_ambiguous_staging_paths(self):
        # Each second walk would otherwise appear unrelated, preserving
        # the first walk's binding despite a potentially identical cwd.
        for cwd in (r"C:\out\temp\stage.", "C:\\out\\temp\\stage ", r"C:\out\temp\stage.\nested",
                    r"C:\out\temp\STAGE~1", r"C:\out\temp\stage:stream", r"C:\out\temp\NUL.txt",
                    r"C:\out\temp\.\stage", r"C:\out\temp\..\temp\stage", r"C:\out\temp\\stage",
                    r"\\?\C:\out\temp\stage", r"\\.\C:\out\temp\stage", r"\\host\share\stage"):
            body = self._overlap({}, pid=20)
            body["events"][2]["cwd"] = cwd
            with self.subTest(cwd=cwd), self.assertRaisesRegex(ValueError, "ambiguous observed path"):
                replay(Graph(), _seal(body), self.policy)

        # A malformed image basename must not evade the shadow check.
        # Exercise the same rule on walk entries and independent recipes.
        for name in ("lib.dll.", "lib.dll ", "LIB~1.DLL", "lib.dll::$DATA", "con .dll", "a?b", "a\tb"):
            body = deepcopy(self.body)
            body["events"][2]["path"] = "C:\\other\\" + name
            with self.subTest(image=name), self.assertRaisesRegex(ValueError, "ambiguous observed path"):
                replay(Graph(), _seal(body), self.policy)
            with self.subTest(walk=name), self.assertRaisesRegex(ValueError, "ambiguous observed path"):
                replay(Graph(), _seal(self._overlap({name: self.lib})), self.policy)
            body = deepcopy(self.body)
            body["recipes"][self.data] = [["nested/" + name, self.lib]]
            with self.subTest(recipe=name), self.assertRaisesRegex(ValueError, "ambiguous observed path"):
                replay(Graph(), _seal(body), self.policy)

    def test_staging_scope_and_occurrences(self):
        # A walk of another subtree says nothing about the inherited DLL.
        # A matching recheck retains the parent's binding. A changed image
        # in a child's own walk belongs to that new occurrence alone.
        for body, sha, occurrence in (
                (self._overlap({}, subdir=r"\lib.dll-other\valid name.v1"), self.lib, "1/1"),
                (self._overlap({"lib.dll": self.lib}, pid=20), self.lib, "1/1"),
                (self._overlap({"lib.dll": self.data}), self.data, "2/1")):
            with self.subTest(occurrence=occurrence, sha=sha):
                body["events"][3]["sha256"] = sha
                trace, graph = _seal(body), Graph()
                summary = replay(graph, trace, self.policy)
                pin = trace["sha256"]
                mapped = [edge[2] for edge in graph.events[pin] if edge[0] == "mapped"]
                self.assertEqual(mapped, [f"staged:{pin}/1/0", f"staged:{pin}/{occurrence}"])
                self.assertEqual(summary["mapped"], 2)
                self.assertEqual(summary["staged"], 3 + len(body["events"][2]["stage"]["files"]))

    @unittest.skipUnless(sys.platform == "win32" and sys.maxsize > 2**32, "requires 64-bit Windows")
    def test_owned_processes(self):
        from unittest.mock import patch
        from inventory_runtime_win import observe

        # An external junction resolving into TEMP cannot skip the walk.
        watcher = _Temp.__new__(_Temp)
        watcher.root = Path(self.body["temporary"])
        with patch.object(Path, "resolve", return_value=watcher.root / "stage"):
            with self.assertRaisesRegex(ValueError, "ambiguous runtime cwd"):
                watcher.snapshot(Path(r"C:\other\junction"))

        leader = """
import os, pathlib, subprocess, sys
d = pathlib.Path(os.environ['TEMP']) / 'stage'
d.mkdir()
(d / 'second').write_bytes(b'2')
(d / 'first').write_bytes(b'1')
subprocess.run([sys.executable, '-I', '-B', '-c', sys.argv[1]], cwd=d, check=True)
"""
        worker = """
import subprocess, sys
child = subprocess.run([sys.executable, '-I', '-B', '-c', 'raise SystemExit(17)'])
if child.returncode != 17:
    raise SystemExit(1)
"""
        with tempfile.TemporaryDirectory() as directory, open(os.devnull, "wb") as log:
            observation = observe([sys.executable, "-I", "-B", "-c", leader, worker],
                                  Path(directory).resolve(), log)
        self.assertEqual(observation["accounting"], dict(total=3, active=0))
        events = observation["events"]
        roots = [e for e in events if e["operation"] == "start"]
        self.assertEqual([r["parent"] for r in roots], [-1, 0, roots[1]["index"]])
        self.assertEqual(roots[1]["stage"]["created"], ["second", "first"])
        self.assertEqual(roots[1]["stage"]["files"], {"second": digest(b"2"), "first": digest(b"1")})
        self.assertEqual(observation["staging"], "creation-ids-v1")
        self.assertEqual(roots[1]["stage"]["creationIds"], roots[2]["stage"]["creationIds"])
        first, second = roots[1]["stage"]["creationIds"]
        self.assertLess(first, second)
        self.assertTrue(any(e["operation"] == "load" for e in events))
        self.assertEqual([e["code"] for e in events if e["operation"] == "exit"], [17, 0, 0])
        self.assertNotIn(leader.encode(), encode(events))


if __name__ == "__main__":
    unittest.main()
