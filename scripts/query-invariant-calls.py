"""Find repeated global calls in nested List maps in a native Lean readback.

Pass readback.json from replay-lean-declarations.py, beside its report.json.
Look for two directly nested maps at the head of a definition. Report unary
calls on the inner element and shared value dependencies present in the batch.
This is a syntactic diagnostic. It neither checks Lean proofs nor authorizes edits.
"""
import argparse
import json
from pathlib import Path

from inventory_store import Reader, digest, fields_of, require


MAPS = {"List.map", "List.flatMap", "List.filterMap"}


class Body:
    """Read the application/lambda fragment of SortReplay's postorder DAG."""

    def __init__(self, record, root):
        names, terms = {}, {}
        for i, node in enumerate(record["nodes"]):
            if node == "anonymous":
                names[i] = ""
                continue
            if node == "zero":
                continue
            (tag, data), = node.items()
            if tag in ("str", "num"):
                parent = names[data["parent"]]
                part = data["s"] if tag == "str" else str(data["index"])
                require(part and "." not in part, "unsupported name component")
                names[i] = parent + "." + part if parent else part
            elif tag == "const":
                terms[i] = (tag, names[data["name"]])
            elif tag in ("sort", "natVal", "strVal"):
                terms[i] = (tag, None)
            elif tag == "bvar":
                require(type(data["index"]) is int and data["index"] >= 0, "invalid variable")
                terms[i] = (tag, data["index"])
            elif tag == "app":
                fn, arg = data["fn"], data["arg"]
                require(fn in terms and arg in terms, "invalid application")
                terms[i] = (tag, (fn, arg))
            elif tag in ("lam", "forallE"):
                require(data["body"] in terms and data["domain"] in terms, "invalid binder")
                terms[i] = (tag, data["body"])
            elif tag not in ("succ", "param", "max", "imax"):
                raise ValueError(f"unsupported node {tag} in {root}")
        require(names[record["name"]] == root, "mismatched declaration name")
        self.terms = terms
        self.value = record["value"]

    def spine(self, i):
        args = []
        while self.terms[i][0] == "app":
            i, arg = self.terms[i][1]
            args.append(arg)
        tag, head = self.terms[i]
        return head if tag == "const" else None, args[::-1]

    def mapping(self, i):
        head, args = self.spine(i)
        # Two type arguments, the callback, then the source list.
        if head in MAPS and len(args) == 4 and self.terms[args[2]][0] == "lam":
            return head, self.terms[args[2]][1], args[3]
        return None

    def calls(self, i):
        # Only complete application spines. Never cross another binder:
        # de Bruijn index zero must refer to the inner list element.
        todo, seen = [i], set()
        while todo:
            node = todo.pop()
            if node in seen or self.terms[node][0] != "app":
                continue
            seen.add(node)
            head, args = self.spine(node)
            if head and len(args) == 1 and self.terms[args[0]] == ("bvar", 0):
                yield node, head
            todo.extend(reversed(args))

    def matches(self, root, deps):
        i = self.value
        while self.terms[i][0] == "lam":
            i = self.terms[i][1]
        outer = self.mapping(i)
        if not outer:
            return
        op, j, source = outer
        inner = self.mapping(j)
        if not inner:
            return
        nested, body, xs = inner
        tag, collection = self.terms[xs]
        if tag != "const":
            return
        for call, callee in self.calls(body):
            shared = deps.get(collection, set()) & deps.get(callee, set()) & deps.keys()
            yield dict(root=root, outer=op, outerSource=self.spine(source)[0], inner=nested,
                       collection=collection, callee=callee, sharedValueDependencies=sorted(shared),
                       nodes=dict(outer=i, inner=j, collection=xs, call=call))


def query(path):
    raw = path.read_bytes()
    report = json.loads(path.with_name("report.json").read_bytes())
    require(report["readback"] == digest(raw) and report["refused"] == [],
            "readback does not match a successful replay report")
    bodies, deps = {}, {}
    for key, data in json.loads(raw):
        reader = Reader(bytes.fromhex(data))
        root, _, pin, _, refs, _, payload = fields_of(reader.node_value(), "lean.native.Definition")
        reader.end()
        require(key == "lean.native.definition:" + root and root not in bodies, "invalid or duplicate key")
        require(pin == report["pin"], "inconsistent environment")
        require(isinstance(refs, list) and all(isinstance(x, str) for x in refs), "invalid dependencies")
        bodies[root] = Body(json.loads(payload), root)
        deps[root] = set(refs)
    require(bodies and len(bodies) == report["records"], "incomplete readback")
    return dict(diagnosticOnly=True, readback=report["readback"], pin=report["pin"],
                revision=report["revision"], records=len(bodies),
                matches=[m for root, body in bodies.items() for m in body.matches(root, deps)])


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("readback", type=Path)
    args = parser.parse_args()
    try:
        print(json.dumps(query(args.readback), indent=2))
    except (OSError, ValueError, KeyError, TypeError, AttributeError) as error:
        parser.error(str(error))
