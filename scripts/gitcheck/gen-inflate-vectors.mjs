// Prints the zlib test vectors of Noema/Git/Inflate.lean (reference zlib through node).
// Usage: node scripts/gitcheck/gen-inflate-vectors.mjs
import zlib from 'node:zlib';

const hex = (b) => Buffer.from(b).toString('hex');
const testText = (n) => Array.from({ length: n }, (_, i) => `line ${i} of ${(i * i) % 97}\n`).join('');
const blockTypes = (z) => {
  // first deflate block header of the stream (after the 2-byte zlib header)
  return (z[2] >> 1) & 3;
};
const out = [];
const emit = (name, text, z, note) => out.push({ name, len: Buffer.byteLength(text), z, note });

emit('empty', '', zlib.deflateSync(Buffer.from('')), 'fixed');
emit('hello', 'hello hello hello hello\n', zlib.deflateSync(Buffer.from('hello hello hello hello\n')), 'fixed');
emit('stored', 'abc', zlib.deflateSync(Buffer.from('abc'), { level: 0 }), 'stored');
const t60 = testText(60);
emit('dynamic', t60, zlib.deflateSync(Buffer.from(t60)), 'dynamic');
// a run longer than the window distance: overlapping matches
const runs = 'a'.repeat(1000) + 'b'.repeat(300);
emit('runs', runs, zlib.deflateSync(Buffer.from(runs)), '');

// several blocks: full flushes between chunks
const chunks = [testText(30), testText(45), 'tail'];
const d = zlib.createDeflate({ level: 6 });
const parts = [];
d.on('data', (c) => parts.push(c));
d.on('end', () => {
  const z = Buffer.concat(parts);
  emit('multi', chunks.join(''), z, 'several blocks');
  for (const o of out) {
    console.log(`-- ${o.name} (${o.note}${o.name === 'dynamic' ? ', block type ' + blockTypes(o.z) : ''})`);
    console.log(`${o.name} ${o.len} ${hex(o.z)}`);
  }
});
let i = 0;
const next = () => {
  if (i < chunks.length) {
    d.write(chunks[i++]);
    d.flush(zlib.constants.Z_FULL_FLUSH, next);
  } else d.end();
};
next();
