// Rewrites a git pack (and its v2 index) as pack version 3: same entries, version field 3, new trailers.
// Usage: node v3pack.mjs <path-without-extension>   (reads X.pack and X.idx, writes them in place)
import fs from 'node:fs';
import crypto from 'node:crypto';
const sha1 = (b) => crypto.createHash('sha1').update(b).digest();
const base = process.argv[2];
const pack = fs.readFileSync(base + '.pack');
const idx = fs.readFileSync(base + '.idx');
pack.writeUInt32BE(3, 4);
const body = pack.subarray(0, pack.length - 20);
const trailer = sha1(body);
trailer.copy(pack, pack.length - 20);
trailer.copy(idx, idx.length - 40);
sha1(idx.subarray(0, idx.length - 20)).copy(idx, idx.length - 20);
fs.writeFileSync(base + '.pack', pack);
fs.writeFileSync(base + '.idx', idx);
