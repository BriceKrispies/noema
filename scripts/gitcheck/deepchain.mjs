// Writes a git repository whose single pack holds deep delta chains, which git's own packer will not make:
//   v000..v299  a chain of 300 OFS_DELTA entries (each the previous file plus one line)
//   w000..w059  a chain of 60 REF_DELTA entries
//   big.bin     a 24 MiB blob (size field of several bytes, a long inflate), stored as one whole entry
// plus the tree and the commit.  The index is made by `git index-pack` (the oracle's own tool, outside Noema).
// Usage: node deepchain.mjs <empty-dir>
import fs from 'node:fs';
import zlib from 'node:zlib';
import crypto from 'node:crypto';
import { execFileSync } from 'node:child_process';
import path from 'node:path';

const dir = process.argv[2];
const sha1 = (b) => crypto.createHash('sha1').update(b).digest();
const oid = (kind, body) => sha1(Buffer.concat([Buffer.from(`${kind} ${body.length}\0`), body]));
const varint = (n) => { const o = []; do { let c = n & 127; n = Math.floor(n / 128); if (n) c |= 128; o.push(c); } while (n); return Buffer.from(o); };
const entryHeader = (type, size) => {
  const o = []; let c = (type << 4) | (size & 15); size = Math.floor(size / 16);
  while (size) { o.push(c | 128); c = size & 127; size = Math.floor(size / 128); }
  o.push(c); return Buffer.from(o);
};
const ofsEncode = (n) => { const o = [n & 127]; n = Math.floor(n / 128); while (n) { n -= 1; o.push(128 | (n & 127)); n = Math.floor(n / 128); } return Buffer.from(o.reverse()); };
const appendDelta = (base, line) => { // copy the whole base, then insert `line`
  const sz = base.length;
  const flags = 0x80 | 0x01 | 0x10 | 0x20 | 0x40;
  return Buffer.concat([varint(sz), varint(sz + line.length), Buffer.from([flags, 0, sz & 255, (sz >> 8) & 255, (sz >> 16) & 255]), Buffer.from([line.length]), line]);
};

const parts = []; let pos = 12; let count = 0;
const add = (buf) => { parts.push(buf); const at = pos; pos += buf.length; count++; return at; };
const whole = (type, body) => add(Buffer.concat([entryHeader(type, body.length), zlib.deflateSync(body)]));

const files = []; // [name, id]
// OFS chain
let cur = Buffer.from(Array.from({ length: 200 }, (_, i) => `row ${i} of the chained file\n`).join(''));
let curOff = whole(3, cur); files.push(['v000', oid('blob', cur)]);
for (let i = 1; i < 300; i++) {
  const line = Buffer.from(`extra line ${i} appended to the chain\n`);
  const delta = appendDelta(cur, line);
  const here = add(Buffer.concat([entryHeader(6, delta.length), ofsEncode(pos - curOff), zlib.deflateSync(delta)]));
  cur = Buffer.concat([cur, line]); curOff = here;
  files.push([`v${String(i).padStart(3, '0')}`, oid('blob', cur)]);
}
// REF chain
let rcur = Buffer.from(Array.from({ length: 100 }, (_, i) => `ref row ${i}\n`).join(''));
whole(3, rcur); files.push(['w000', oid('blob', rcur)]);
for (let i = 1; i < 60; i++) {
  const line = Buffer.from(`ref extra ${i}\n`);
  const delta = appendDelta(rcur, line);
  add(Buffer.concat([entryHeader(7, delta.length), oid('blob', rcur), zlib.deflateSync(delta)]));
  rcur = Buffer.concat([rcur, line]);
  files.push([`w${String(i).padStart(3, '0')}`, oid('blob', rcur)]);
}
// a large blob (compressible and not)
const big = Buffer.alloc(24 * 1024 * 1024);
for (let i = 0; i < big.length; i++) big[i] = (i % 251) ^ ((i >> 12) & 255);
whole(3, big); files.push(['big.bin', oid('blob', big)]);
// tree (sorted by name) and commit
files.sort((a, b) => (a[0] < b[0] ? -1 : 1));
const tree = Buffer.concat(files.map(([n, id]) => Buffer.concat([Buffer.from(`100644 ${n}\0`), id])));
whole(2, tree);
const commit = Buffer.from(`tree ${oid('tree', tree).toString('hex')}\nauthor f <f@example.invalid> 1 +0000\ncommitter f <f@example.invalid> 1 +0000\n\ndeep chains\n`);
whole(1, commit);

const head = Buffer.alloc(12); head.write('PACK'); head.writeUInt32BE(2, 4); head.writeUInt32BE(count, 8);
const body = Buffer.concat([head, ...parts]);
const pack = Buffer.concat([body, sha1(body)]);
execFileSync('git', ['init', '-q', '-b', 'main', dir]);
const packDir = path.join(dir, '.git', 'objects', 'pack');
const tmp = path.join(dir, 'in.pack'); fs.writeFileSync(tmp, pack);
execFileSync('git', ['-C', dir, 'index-pack', '--stdin', '-v'], { input: pack, stdio: ['pipe', 'ignore', 'ignore'] });
fs.rmSync(tmp);
fs.writeFileSync(path.join(dir, '.git', 'refs', 'heads', 'main'), oid('commit', commit).toString('hex') + '\n');
console.log(`deep chain pack: ${count} entries, ${pack.length} bytes, commit ${oid('commit', commit).toString('hex')}`);
