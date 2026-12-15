"""Independent Python encoders for the worked examples of WG-6764 (no use of the noema blocks).

The functions restate, in plain Python, the bytes that the blocks `canon.*`, `memo.*`, `job.*` and `sim.*` of the specification
produce, so that the hexadecimal strings stated in the specification can be checked by `translate.py selftest`.
BLAKE3 is the reference construction of the BLAKE3 paper (section 2), written here because the Python standard library has no BLAKE3.
"""
import struct

IV = [0x6A09E667, 0xBB67AE85, 0x3C6EF372, 0xA54FF53A, 0x510E527F, 0x9B05688C, 0x1F83D9AB, 0x5BE0CD19]
PERM = [2, 6, 3, 10, 7, 0, 4, 13, 1, 11, 12, 5, 9, 14, 15, 8]
CHUNK_START, CHUNK_END, PARENT, ROOT, DERIVE_KEY_CONTEXT, DERIVE_KEY_MATERIAL = 1, 2, 4, 8, 32, 64
M32 = 0xFFFFFFFF


def _rotr(x, n):
    return ((x >> n) | (x << (32 - n))) & M32


def _g(v, a, b, c, d, mx, my):
    v[a] = (v[a] + v[b] + mx) & M32
    v[d] = _rotr(v[d] ^ v[a], 16)
    v[c] = (v[c] + v[d]) & M32
    v[b] = _rotr(v[b] ^ v[c], 12)
    v[a] = (v[a] + v[b] + my) & M32
    v[d] = _rotr(v[d] ^ v[a], 8)
    v[c] = (v[c] + v[d]) & M32
    v[b] = _rotr(v[b] ^ v[c], 7)


def _compress(cv, block, counter, blen, flags):
    m = list(struct.unpack("<16I", block))
    v = list(cv) + IV[:4] + [counter & M32, (counter >> 32) & M32, blen, flags]
    for r in range(7):
        _g(v, 0, 4, 8, 12, m[0], m[1])
        _g(v, 1, 5, 9, 13, m[2], m[3])
        _g(v, 2, 6, 10, 14, m[4], m[5])
        _g(v, 3, 7, 11, 15, m[6], m[7])
        _g(v, 0, 5, 10, 15, m[8], m[9])
        _g(v, 1, 6, 11, 12, m[10], m[11])
        _g(v, 2, 7, 8, 13, m[12], m[13])
        _g(v, 3, 4, 9, 14, m[14], m[15])
        if r < 6:
            m = [m[i] for i in PERM]
    return [v[i] ^ v[i + 8] for i in range(8)] + [v[i + 8] ^ cv[i] for i in range(8)]


def _words(b):
    return list(struct.unpack("<8I", b))


def _hash(data, key_words, flags):
    """BLAKE3 with 32 bytes of output: the chunk chaining values, the tree of parents, the root."""
    chunks = [data[i:i + 1024] for i in range(0, len(data), 1024)] or [b""]
    nodes = []  # (cv, ...) of finished subtrees; the last chunk is held back as the possible root
    stack = []

    def chunk_output(chunk, idx):
        cv = list(key_words)
        blocks = [chunk[i:i + 64] for i in range(0, len(chunk), 64)] or [b""]
        for bi, blk in enumerate(blocks):
            f = flags | (CHUNK_START if bi == 0 else 0) | (CHUNK_END if bi == len(blocks) - 1 else 0)
            blen = len(blk)
            blk = blk + b"\0" * (64 - blen)
            if bi == len(blocks) - 1:
                return (cv, blk, idx, blen, f)
            cv = _compress(cv, blk, idx, blen, f)[:8]

    def out_cv(o, root=False):
        cv, blk, ctr, blen, f = o
        return _compress(cv, blk, ctr, blen, f | (ROOT if root else 0))[:8]

    def parent(l, r):
        return (list(key_words), struct.pack("<16I", *(l + r)), 0, 64, flags | PARENT)

    total = len(chunks)
    # merge as a binary tree by the rule: the left subtree is the largest power of two chunks below the count
    def tree(lo, hi):
        if hi - lo == 1:
            return chunk_output(chunks[lo], lo)
        n = hi - lo
        p = 1
        while p * 2 < n:
            p *= 2
        left = out_cv(tree(lo, lo + p))
        right = out_cv(tree(lo + p, hi))
        return parent(left, right)

    root = tree(0, total)
    return struct.pack("<8I", *out_cv(root, root=True))


def blake3(data):
    return _hash(data, IV, 0)


def blake3_derive_key(context, data):
    ctx_key = _hash(context.encode("utf-8"), IV, DERIVE_KEY_CONTEXT)
    return _hash(data, _words(ctx_key), DERIVE_KEY_MATERIAL)


def varint(n):
    out = bytearray()
    while True:
        b = n & 0x7F
        n >>= 7
        if n:
            out.append(b | 0x80)
        else:
            out.append(b)
            return bytes(out)


# the derived encoders of the fixture types of `translate.py selftest` (serialization.md section 2.5, WG-6781), written from the
# rules of section 2 and not from the translator's text: Pt { x: u32, name: String }, Shape { Dot, Line(Pt, u8),
# Named { label: Option<String> } }, Bag { items: Vec<u16>, index: OrdMap<String, u32> }
def der_str(s):
    b = s.encode("utf-8")
    return varint(len(b)) + b


def der_pt(x, name):
    return varint(x) + der_str(name)


def der_shape(v):
    if v[0] == "Dot":
        return varint(0)
    if v[0] == "Line":
        return varint(1) + der_pt(*v[1]) + bytes([v[2]])
    return varint(2) + (b"\x00" if v[1] is None else b"\x01" + der_str(v[1]))


def der_bag(items, index):
    out = varint(len(items)) + b"".join(varint(x) for x in items)
    pairs = sorted(index.items())
    return out + varint(len(pairs)) + b"".join(der_str(k) + varint(v) for k, v in pairs)


JOB_KINDS = ["GeneratorEval", "CanonicalRender", "SimRun", "Compile", "Validate", "ScatterTile", "TerrainBuild", "RigAutoWeights",
             "RevisionRenderDiff", "AnimBake", "CurveSimplify", "PixelDiffCount", "ArtConstraintCheck", "Geometry"]
DERIVED_KINDS = ["JobOutput", "Render", "Generator", "Export", "Simulation"]


def canon_str(s):
    b = s.encode("utf-8")
    return varint(len(b)) + b


def canon_derived_job_output(job_kind):
    return varint(0) + varint(JOB_KINDS.index(job_kind))


def identity_inline(b):
    return varint(0) + varint(len(b)) + b


def identity_by_hash(h32):
    assert len(h32) == 32
    return varint(1) + h32


def memo_key(kind_bytes, identity_bytes):
    return blake3(kind_bytes + identity_bytes)


def canon_effect_id(actor, command, index):
    return canon_str(actor) + varint(command) + varint(index)


def derive_job_id(actor, command, index):
    """The raw u128 of the derived id: (little-endian first 16 bytes) masked to 127 bits, origin bit 127 set."""
    h = blake3_derive_key("eidovra.job-id.v1", b"job" + canon_effect_id(actor, command, index))
    raw = int.from_bytes(h[:16], "little") & ((1 << 127) - 1)
    return raw | (1 << 127), h


def le(n, width):
    return (n % (1 << (8 * width))).to_bytes(width, "little")


def frame(tag, version, payload):
    return le(tag, 1) + le(version, 2) + le(len(payload), 4) + payload


def step_job_input(start_hash32, steps, inputs_bytes_list, recording_bytes_or_none):
    payload = start_hash32 + le(steps, 8) + le(len(inputs_bytes_list), 8) + b"".join(inputs_bytes_list)
    payload += b"\x00" if recording_bytes_or_none is None else b"\x01" + recording_bytes_or_none
    return frame(8, 1, payload)


# the rows of ADR-1174 (serialization.md sections 2, 2.6): zigzag for the signed integers, the unsigned varint for `u128` and
# `char`, `f32` in four little-endian bytes with -0.0 as +0.0, and the fixed array with no count. Written from the rules of section
# 2, not from the translator's text.
def zigzag(n):
    return varint(2 * n if n >= 0 else -2 * n - 1)


def der_ints(a, b, c, d, e, f):
    """Ints { a: i8, b: i16, c: i32, d: i128, e: u128, f: [u8; 3] } (the fixture of canon_selftest)."""
    return zigzag(a) + zigzag(b) + zigzag(c) + zigzag(d) + varint(e) + bytes(f)


def der_gen_arr(v, xs):
    """Gen<[u8; 2]> { v: [u8; 2], xs: [[u8; 2]; 2] }: the fixed arrays have no count."""
    return bytes(v) + b"".join(bytes(x) for x in xs)


def der_gen_vec(v, xs):
    """Gen<Vec<u8>> { v: Vec<u8>, xs: [Vec<u8>; 2] }: the vectors carry their counts, the outer array does not."""
    vec = lambda x: varint(len(x)) + bytes(x)
    return vec(v) + b"".join(vec(x) for x in xs)


def f32_bytes(v):
    return b"\x00" * 4 if v == 0.0 else struct.pack("<f", v)


def row_bytes(ty, text):
    """The bytes of one worked row of serialization.md section 2.6: the type, the value text and the bytes are the table cells."""
    t = text.strip()
    if ty in ("i8", "i16", "i32", "i64", "i128"):
        return zigzag(int(t))
    if ty in ("u16", "u32", "u64", "u128"):
        return varint(int(t))
    if ty == "f32":
        return f32_bytes(float(t))
    if ty == "char":
        return varint(int(t[2:], 16) if t.startswith("U+") else ord(t.strip("'")))
    if ty.startswith("[u8; "):
        n = int(ty[len("[u8; "):-1])
        vals = [int(x) for x in t.strip("[]").split(",")]
        assert len(vals) == n, ty
        return bytes(vals)
    raise ValueError(ty)
