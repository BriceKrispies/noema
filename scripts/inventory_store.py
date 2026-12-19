"""Independent reader of Noema's canonical objects and SQLite v3 revisions.

For formal census checks we require a fresh, linear store. We do not interpret
the candidate's JSON as object bytes. All links start at the independently
specified revision and snapshot hash. Unknown encodings fail closed.
"""
from contextlib import contextmanager, closing
from hashlib import sha256
import json
import re
import sqlite3
from dataclasses import dataclass


@dataclass(frozen=True)
class Literal:
    tag: int
    payload: object = None


KINDS = "type effect defn machine prop evidence resource note foreign mir spirv tool primitive cmdschema value source census".split()


def require(ok, why):
    if not ok:
        raise ValueError(why)


def digest(data):
    return sha256(data).hexdigest()


def encode(obj):
    return json.dumps(obj, ensure_ascii=True, allow_nan=False, sort_keys=True, separators=(",", ":")).encode()


def history(sql, revision):
    """Validate the fresh store or its ownership child and return the common history through revision 2."""
    expected_tables = {"objects", "meta", "revisions", "revision_edits", "branches", "proposals",
                       "deployments", "provenance", "traces", "verification_results", "artifacts"}
    schema = sql("SELECT type,name,sql FROM sqlite_schema ORDER BY type,name").fetchall()
    require({name for ty, name, _ in schema if ty == "table"} == expected_tables and
            all(ty == "table" or ty == "index" and ddl is None for ty, _, ddl in schema),
            "unexpected store schema")
    for table in expected_tables - {"objects", "meta", "revisions", "revision_edits", "branches"}:
        require(sql("SELECT 1 FROM " + table + " LIMIT 1").fetchone() is None, "unexpected " + table)
    require(sql("SELECT name,rev,pos FROM branches").fetchall() == [("main", revision, 0)] and
            dict(sql("SELECT key,value FROM meta")) == dict(schema_version="3", clock=str(revision + 1),
                                                               next_proposal="0"), "wrong store state")
    rows = sql("SELECT id,parents,snapshot_id,meta FROM revisions ORDER BY id").fetchall()
    require(len(rows) == revision + 1 and not sql(
        "SELECT 1 FROM revision_edits WHERE rev NOT IN (SELECT id FROM revisions)").fetchone(),
        "extra or missing revisions")
    base = sql("SELECT rev,seq,op,n,obj_id,content_id FROM revision_edits WHERE rev<=2 ORDER BY rev,seq").fetchall()
    return schema, rows[:3], base


def capture_history(report):
    """Legacy reports bind only the snapshot. A present history pin must be valid."""
    if "captureHistorySha256" not in report:
        return None
    pin = report["captureHistorySha256"]
    require(type(pin) is str and re.fullmatch("[0-9a-f]{64}", pin), "invalid capture history pin")
    return pin


def nat(n):
    require(type(n) is int and n >= 0, "invalid length")
    out = bytearray()
    while n >= 128:
        out.append((n & 127) | 128)
        n >>= 7
    out.append(n)
    return bytes(out)


def string(s):
    data = s.encode()
    return nat(len(data)) + data


def snapshot_hash(pairs):
    h = sha256(nat(len(pairs)))
    last = ""
    for name, cid in pairs:
        require(type(name) is str and last < name and re.fullmatch("[0-9a-f]{64}", cid),
                "duplicate, unordered or invalid snapshot entry")
        h.update(string(name) + string(cid))
        last = name
    return h.hexdigest()


def apply(base, edits):
    items, offset = [], 0
    for i, (seq, tag, n, key, cid) in enumerate(edits):
        require(seq == i and type(n) is int, "invalid revision edit sequence")
        if tag == "i":
            require(n == 0 and key and cid, "invalid insert")
            items.append((key, cid))
        else:
            require(tag in ("k", "d") and key is None and cid is None
                    and 0 < n <= len(base) - offset, "invalid edit")
            if tag == "k":
                items.extend(base[offset:offset + n])
            offset += n
    require(offset == len(base), "incomplete parent revision")
    return items


@contextmanager
def snapshot(path, revision, expected, foundation, *, copy_to=None, history_pin=None):
    """Replay edits under one read transaction and rehash every live object."""
    with snapshot_view(path, revision, expected, foundation,
                       copy_to=copy_to, history_pin=history_pin) as (ids, get, _):
        yield ids, get


@contextmanager
def snapshot_view(path, revision, expected, foundation, *, copy_to=None, history_pin=None,
                  parent_pin=None):
    """Expose the same read transaction for additional checks on the authenticated backup view."""
    with closing(sqlite3.connect(path.resolve(strict=True).as_uri() + "?mode=ro", uri=True)) as db:
        db.execute("PRAGMA trusted_schema=OFF")
        db.execute("PRAGMA query_only=ON")
        db.execute("BEGIN")
        sql = db.execute
        require(sql("SELECT value FROM meta WHERE key='schema_version'").fetchall() == [("3",)],
                "unsupported database layout")
        require(type(revision) is int and
                (revision == 2 if parent_pin is None else revision > 2 and history_pin is None) and
                sql("SELECT name,rev FROM branches").fetchall() == [("main", revision)],
                "expected pinned main head in a fresh store")
        if history_pin is not None:
            require(digest(encode(history(sql, revision))) == history_pin, "changed capture history")
        headers = sql("SELECT id,parents,snapshot_id FROM revisions ORDER BY id").fetchall()
        require(len(headers) == revision + 1, "expected linear history")
        require(headers[0][2] == snapshot_hash([]) and headers[1][2] == foundation,
                "different genesis")
        require(not sql("SELECT 1 FROM revision_edits WHERE rev NOT IN (SELECT id FROM revisions)").fetchone(),
                "orphan revision edits")
        pairs = []
        for i, (rev, parents, sid) in enumerate(headers):
            require(rev == i and parents == ("00" if i == 0 else "01" + nat(i-1).hex()),
                    "unexpected revision parent")
            pairs = apply(pairs, sql("SELECT seq,op,n,obj_id,content_id FROM revision_edits "
                                     "WHERE rev=? ORDER BY seq", (i,)))
            require(snapshot_hash(pairs) == sid, "different snapshot membership")
        require(headers[-1][2] == expected, "wrong pinned snapshot")
        if parent_pin is not None:
            require(headers[-2][2] == parent_pin, "wrong pinned parent snapshot")
        ids = dict(pairs)

        def read(cid):
            (kind, encoded), = sql("SELECT kind,bytes FROM objects WHERE content_id=?", (cid,))
            raw = bytes.fromhex(encoded)
            require(raw and raw[0] < len(KINDS) and kind == KINDS[raw[0]]
                    and raw.hex() == encoded and digest(raw) == cid, "object content hash or kind mismatch")
            return raw

        for cid in set(ids.values()):
            read(cid)

        def get(key, content=None):
            cid = ids[key]
            require(content is None or content == cid, "different object binding for " + key)
            return read(cid)

        if copy_to is not None:
            # The native opener starts a write transaction, even for verify.
            # Export exactly the authenticated view (including committed WAL
            # pages) to a private database. Never grant it the retained store.
            with copy_to.open("xb"):
                pass
            with closing(sqlite3.connect(copy_to)) as dest:
                db.backup(dest)
        yield ids, get, sql


class Reader:
    """Strict subset of Canon and DataVal used by ingest and compiler records."""
    def __init__(self, raw):
        self.raw = raw
        self.pos = 0

    def take(self, n):
        require(0 <= n <= len(self.raw) - self.pos, "truncated canonical object")
        self.pos += n
        return self.raw[self.pos - n:self.pos]

    def end(self):
        require(self.pos == len(self.raw), "trailing object data")

    def number(self):
        value = 0
        for shift in range(0, 140, 7):
            b = self.take(1)[0]
            value |= (b & 127) << shift
            if b < 128:
                require(shift == 0 or b != 0, "overlong integer")
                return value
        raise ValueError("oversized integer")

    def text(self):
        return self.take(self.number()).decode()

    def census(self):
        require(self.number() == 16, "expected census")
        repo, tree = self.text(), self.text()
        rows = [tuple(self.text() for _ in range(4)) for _ in range(self.number())]
        self.end()
        return repo, tree, rows

    def value(self, ty):
        require(self.take(2) == b"\x0e\x07" and self.text() == ty and
                self.number() == 0, "unexpected value schema")
        item = self.node_value()
        self.end()
        return fields_of(item, ty)

    def node_value(self):
        require(self.number() == 1, "unsupported data version")
        table = [(self.text(), self.number(), self.number()) for _ in range(self.number())]
        seen = set()

        def node():
            tag = self.number()
            if tag == 0:
                n = self.number()
                return n // 2 if n % 2 == 0 else -(n // 2) - 1
            if tag in (1, 2):
                return tag == 2
            if tag == 3:
                return self.text()
            if tag == 4:
                return Literal(tag)
            if tag in (11, 12):
                return Literal(tag, self.take(4 if tag == 11 else 8))
            if 5 <= tag <= 10 or 14 + len(table) <= tag < 19 + len(table):
                index = tag - 5 if tag < 11 else tag - 14 - len(table) + 6
                n = self.number()
                require(n < 1 << (64, 8, 16, 32, 32, 64, 8, 16, 128, 128, 21)[index],
                        "numeric literal out of range")
                if index == 10:
                    require(n <= 0x10ffff and not 0xd800 <= n <= 0xdfff, "invalid character")
                return Literal(index + 5, n)
            if tag == 13:
                return self.take(self.number())
            require(0 <= tag - 14 < len(table), "unknown constructor")
            sig = table[tag - 14]
            if sig not in seen:
                require(tag == 14 + len(seen), "noncanonical signature table")
                seen.add(sig)
            name, index, arity = sig
            fields = [node() for _ in range(arity)]
            if name == "source.model.Sequence":
                require(index == arity and index <= 2, "bad sequence")
                if index == 2:
                    left, right = fields
                    require(type(left) is list and type(right) is list and left and
                            len(right) - len(left) in (0, 1), "bad sequence split")
                    return left + right
                return fields
            return name, index, fields

        item = node()
        require(len(seen) == len(table), "unused or duplicate signatures")
        return item


def fields_of(row, ty):
    require(type(row) is tuple and row[:2] == (ty, 0), "wrong data constructor for " + ty)
    return row[2]


def source_id(repo, path, mode, blob, data):
    key = f"source:{repo}:{mode}:{blob}:{path}"
    # SourceDecl encodes a list of Nat-encoded UInt8, including non-ASCII bytes.
    h = sha256(b"\x0f" + b"".join(map(string, (repo, path, mode, blob, digest(data)))) + nat(len(data)))
    h.update(re.sub(b"[\x80-\xff]", lambda m: m[0] + b"\x01", data))
    return key, h.hexdigest()
