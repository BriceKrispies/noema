"""Runtime observation controls. Live probe launches only a disposable Python tree."""
from copy import deepcopy
import os
from pathlib import Path
import sys
import tempfile
import unittest

from inventory_audit import encode
from inventory_ownership import Graph
from inventory_runtime import argument, invocation, replay
from inventory_store import digest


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
        self.assertEqual(summary["registrationsWithoutMapping"], [2])
        self.assertEqual(len(summary["unobservedReads"]), 1)
        self.assertFalse(summary["complete"])
        relations = [e[0] for e in next(iter(graph.events.values()))]
        self.assertIn("same-sha256", relations)
        self.assertIn("named-in-argv", relations)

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

    @unittest.skipUnless(sys.platform == "win32" and sys.maxsize > 2**32, "requires 64-bit Windows")
    def test_owned_processes(self):
        from inventory_runtime_win import observe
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
        self.assertTrue(any(e["operation"] == "load" for e in events))
        self.assertEqual([e["code"] for e in events if e["operation"] == "exit"], [17, 0, 0])
        self.assertNotIn(leader.encode(), encode(events))


if __name__ == "__main__":
    unittest.main()
