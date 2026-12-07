"use strict";
// Oracle for the number and string fixture (WG-6541): prints the IEEE binary64 bit pattern that JavaScript holds
// for each value, and the UTF-16 code units of each string. Run under the pinned node in the sandbox; its output
// is committed as numstr.txt and checked by `noema-ts numbers`.
//
// A value is read back through a DataView, so the bits are the ones an engine actually holds for it. A NaN's bits
// are printed as observed (an engine may quiet a signaling NaN); its class is what the fixture checks.
const dv = new DataView(new ArrayBuffer(8));

function bitsOf(v) {
  dv.setFloat64(0, v);
  return dv.getBigUint64(0).toString(16).padStart(16, "0");
}
function fromBits(hex) {
  dv.setBigUint64(0, BigInt("0x" + hex));
  return dv.getFloat64(0);
}
function label(v) {
  if (Number.isNaN(v)) return "nan";
  if (v === Infinity) return "inf+";
  if (v === -Infinity) return "inf-";
  if (v === 0) return Object.is(v, -0) ? "zero-" : "zero+";
  return (v < 0 ? "fin-" : "fin+");
}

const numbers = [
  0, -0, 1, -1, 0.1, 0.1 + 0.2, 1e308, 5e-324, -5e-324, Number.MAX_VALUE, -Number.MAX_VALUE,
  Number.MIN_VALUE, Number.EPSILON, 2 ** 53, 2 ** 53 + 1, 9007199254740993, Infinity, -Infinity,
  NaN, 1 / 3, 4.35, 123456789012345680000,
  // NaN payloads, written through the bits and read back as the engine holds them
  fromBits("7ff8000000000001"), fromBits("fff8000000000000"), fromBits("7ff0000000000001"),
];

for (const v of numbers) {
  process.stdout.write(`NUM ${bitsOf(v)} ${label(v)}\n`);
}

// strings as UTF-16 code units, four lowercase hex digits per unit (the export's u16 form)
const strings = [
  "", "abc", "\u0000", "￿", "\ud800", "\udc00", "a\ud800b", "a\udc00b", "𐀀", "😀",
  "􏿿", "\ud800\ud800",
];
for (const s of strings) {
  let hex = "";
  for (let i = 0; i < s.length; i++) hex += s.charCodeAt(i).toString(16).padStart(4, "0");
  process.stdout.write(`STR ${s.length} ${hex}\n`);
}
