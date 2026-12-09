// ArrayBuffer and the typed arrays (ECMA-262 25.1, 23.2), WG-6642: element conversions of each type, views over one
// buffer, out-of-range indices, the construction errors (V8's messages) and ArrayBuffer.isView.

export function u8(x: number): number {
  const a = new Uint8Array(1);
  a[0] = x;
  return a[0];
}

export function i8(x: number): number {
  const a = new Int8Array(1);
  a[0] = x;
  return a[0];
}

export function u8c(x: number): number {
  const a = new Uint8ClampedArray(1);
  a[0] = x;
  return a[0];
}

export function i16(x: number): number {
  const a = new Int16Array(1);
  a[0] = x;
  return a[0];
}

export function u16(x: number): number {
  const a = new Uint16Array(1);
  a[0] = x;
  return a[0];
}

export function i32(x: number): number {
  const a = new Int32Array(1);
  a[0] = x;
  return a[0];
}

export function u32(x: number): number {
  const a = new Uint32Array(1);
  a[0] = x;
  return a[0];
}

export function f32(x: number): number {
  const a = new Float32Array(1);
  a[0] = x;
  return a[0];
}

export function f64(x: number): number {
  const a = new Float64Array(1);
  a[0] = x;
  return a[0];
}

export function lengthOf(n: number): number {
  return new Uint16Array(n).length;
}

export function sumOfArray(): number {
  const a = new Uint8Array([1, 2, 300, 4]);
  let s = 0;
  for (let i = 0; i < a.length; i++) {
    s = s + a[i];
  }
  return s;
}

export function sumForOf(): number {
  const a = new Int16Array([5, -7, 70000]);
  let s = 0;
  for (const v of a) {
    s = s + v;
  }
  return s;
}

/** Two views over one buffer: a little-endian 32-bit store read back as bytes. */
export function sharedBuffer(): number {
  const b = new ArrayBuffer(8);
  const bytes = new Uint8Array(b);
  const words = new Uint32Array(b);
  words[0] = 0x01020304;
  return bytes[0] * 1000 + bytes[1] * 100 + bytes[2] * 10 + bytes[3];
}

export function viewWindow(): number {
  const b = new ArrayBuffer(16);
  const v = new Uint16Array(b, 4, 3);
  return v.byteOffset * 1000 + v.length * 100 + v.byteLength;
}

export function viewRest(): number {
  const b = new ArrayBuffer(12);
  const v = new Int32Array(b, 4);
  return v.length;
}

export function bufferOf(): number {
  const a = new Float64Array(3);
  return a.buffer.byteLength + a.byteLength;
}

export function bufferLength(n: number): number {
  return new ArrayBuffer(n).byteLength;
}

export function misaligned(): number {
  return new Uint32Array(new ArrayBuffer(16), 2).length;
}

export function badMultiple(): number {
  return new Uint32Array(new ArrayBuffer(10)).length;
}

export function beyond(): number {
  return new Uint8Array(new ArrayBuffer(4), 5).length;
}

export function tooLong(): number {
  return new Uint8Array(new ArrayBuffer(4), 2, 3).length;
}

export function outOfRange(): number {
  const a = new Uint8Array(2);
  a[5] = 9;
  a[-1] = 9;
  return (a[5] === undefined ? 1 : 0) + (a[-1] === undefined ? 10 : 0) + a.length * 100;
}

export function fractionalIndex(): number {
  const a = new Uint8Array(2);
  const r = (a as unknown as Record<string, number>)["1.5"];
  return r === undefined ? 1 : 0;
}

export function fromTyped(): number {
  const a = new Uint8Array(new Int16Array([-1, 257, 3]));
  return a[0] * 10000 + a[1] * 100 + a[2];
}

export function isViewTyped(): boolean {
  return ArrayBuffer.isView(new Uint8Array(1));
}

export function isViewBuffer(): boolean {
  return ArrayBuffer.isView(new ArrayBuffer(1));
}

export function isViewNumber(): boolean {
  return ArrayBuffer.isView(5);
}

export function instanceOfBuffer(): boolean {
  return new ArrayBuffer(1) instanceof ArrayBuffer;
}

export function typedNotBuffer(): boolean {
  return (new Uint8Array(1) as unknown) instanceof ArrayBuffer;
}
