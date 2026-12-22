// WG-7332. Reproduce the native default (non-locale) String case data from
// the project's pinned Node. No host calls participate in native evaluation.
// The only default context rule, Final_Sigma, is implemented in JsStrings.
import {readFileSync, writeFileSync} from 'node:fs';
import {fileURLToPath} from 'node:url';
import {createHash} from 'node:crypto';

const pins = JSON.parse(readFileSync(new URL('../pins.json', import.meta.url), 'utf8'));
const sha = createHash('sha256').update(readFileSync(process.execPath)).digest('hex');
if (process.versions.node !== pins.node.version || process.versions.unicode !== '17.0' ||
    sha !== pins.node.files['node.exe']) {
  throw new Error('Expected the pinned Node executable and Unicode 17.0');
}

const filename = fileURLToPath(new URL('../TypeScriptPlugin/UnicodeCase.hex', import.meta.url));
const cased = /\p{Cased}/u, ignorable = /\p{Case_Ignorable}/u;
const payload = [0]; // zero means no change in either direction
const result = [];
function append(str) {
  for (let i = 0; i < str.length; i++) payload.push(str.charCodeAt(i));
}
for (let cp = 0; cp <= 0x10ffff; cp++) {
  const s = String.fromCodePoint(cp);
  const lower = s.toLowerCase(), upper = s.toUpperCase();
  const l = lower === s ? '' : lower, u = upper === s ? '' : upper;
  const at = l || u ? payload.length : 0;
  if (at >= 0x4000 || l.length > 255 || u.length > 255) throw new Error('Case record overflow');
  if (at) {
    payload.push(l.length + 256 * u.length);
    append(l);
    append(u);
  }
  // A character that is both cased and ignorable is skipped in context.
  result.push(4 * at + (ignorable.test(s) ? 2 : cased.test(s) ? 1 : 0));
}

// The root has 272 pointers. Each subsequent level selects six bits.
// Identical pages share storage. All offsets are in 16-bit words.
const words = [0, ...Array(272).fill(0)];
function intern(values) {
  const pages = new Map(), offsets = [];
  for (let i = 0; i < values.length; i += 64) {
    const chunk = values.slice(i, i + 64);
    const key = chunk.join(',');
    if (!pages.has(key)) {
      pages.set(key, words.length);
      words.push(...chunk);
    }
    offsets.push(pages.get(key));
  }
  return offsets;
}
const root = intern(intern(result));
if (root.length !== 272 || words.length >= 65536) throw new Error('Case trie overflow');
words[0] = words.length;
for (let i = 0; i < root.length; i++) words[i + 1] = root[i];
words.push(...payload);
const bytes = Buffer.alloc(words.length * 2);
words.forEach((x, i) => bytes.writeUInt16LE(x, 2 * i));
const data = bytes.toString('hex') + '\n';
if (process.argv[2] === '--write') writeFileSync(filename, data);
else if (readFileSync(filename, 'utf8').replace(/\r\n/g, '\n') !== data)
  throw new Error('Unicode case data differs from pinned runtime');
console.log('Unicode 17.0 case table, ' + words.length + ' words, ' + result.length + ' code points');
