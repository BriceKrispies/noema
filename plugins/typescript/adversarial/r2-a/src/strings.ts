// String methods, comparisons, templates and iteration at their edges (UTF-16 code units, empty strings, surrogates,
// white space outside ASCII). One exported function per edge or combination.

/** trimStart over the white space that JavaScript trims (U+FEFF, U+3000, U+2028) and the characters it keeps (U+0085,
 * U+180E, U+200B). */
export function trimStartEdges(s: string): string {
  return s.trimStart();
}

/** trimEnd over line terminators and trailing no-break space, keeping a trailing lone surrogate. */
export function trimEndEdges(s: string): string {
  return s.trimEnd();
}

/** trim followed by length: the length counts code units after the white space is removed. */
export function trimBothLength(s: string): number {
  return s.trim().length;
}

/** repeat with a count that is a fraction, NaN, a negative zero or a value that truncates to zero. */
export function repeatCount(s: string, n: number): string {
  return s.repeat(n);
}

/** repeat on the empty string receiver: the count is checked but the result is always empty. */
export function repeatEmptyReceiver(n: number): string {
  return "".repeat(n);
}

/** padStart with a two-unit fill and a fractional or NaN target length. */
export function padWithFill(s: string, n: number): string {
  return s.padStart(n, "ab");
}

/** padStart with the default fill (a space) and a target length that is zero or negative. */
export function padDefaultFill(s: string, n: number): string {
  return s.padStart(n);
}

/** codePointAt at a high surrogate, a low surrogate, a pair, a fraction, a negative zero and out of range. */
export function codePointAtIndex(s: string, i: number): number | undefined {
  return s.codePointAt(i);
}

/** length of a string made of a surrogate pair, of a lone surrogate and of the empty string. */
export function unitLength(s: string): number {
  return s.length;
}

/** Less-than on strings whose first unit is a surrogate against a high BMP character (code units, not code points). */
export function lessThanSurrogates(a: string, b: string): boolean {
  return a < b;
}

/** Less-or-equal on strings where one is a proper prefix of the other, including the empty string. */
export function lessEqualPrefix(a: string, b: string): boolean {
  return a <= b;
}

/** Greater-than on strings that differ in the high surrogate of a pair against a BMP character. */
export function greaterThanCodeUnits(a: string, b: string): boolean {
  return a > b;
}

/** startsWith with the empty pattern and with a pattern longer than the string. */
export function startsWithEmpty(s: string, p: string): boolean {
  return s.startsWith(p);
}

/** endsWith with a pattern longer than the string, and the empty pattern. */
export function endsWithOverlong(s: string, p: string): boolean {
  return s.endsWith(p);
}

/** includes with the empty pattern on the empty string and on a non-empty string. */
export function includesEmpty(s: string, p: string): boolean {
  return s.includes(p);
}

/** split with an empty separator (one piece per code unit) joined back with a bar. */
export function splitByUnits(s: string, sep: string): string {
  return s.split(sep).join("|");
}

/** split by a separator that is absent, empty and trailing: the number of pieces. */
export function splitCount(s: string, sep: string): number {
  return s.split(sep).length;
}

/** A template literal of one number: -0 prints as 0, NaN, the infinities, and the 2^53 boundary. */
export function templateNumber(x: number): string {
  return `${x}`;
}

/** A template literal of a sum that rounds at 2^53 (the sum is printed, not the operands). */
export function templateNumberSum(a: number, b: number): string {
  return `n=${a + b}`;
}

/** Concatenation of the empty string with a product that can be a negative zero or NaN. */
export function concatSignedZero(x: number): string {
  return "" + x * 0;
}

/** A template literal of a boolean, a null, an undefined and a product that can be a negative zero. */
export function templateNullish(b: boolean, n: number): string {
  return `${b}-${null}-${undefined}-${n * 0}`;
}

/** for...of over a string: a surrogate pair is one iteration, a lone surrogate is one iteration. */
export function forOfSurrogatePairs(s: string): number {
  let n = 0;
  for (const ch of s) {
    n = n + 1;
  }
  return n;
}

/** for...of over a string that builds a result: each code point followed by a bar. */
export function forOfJoined(s: string): string {
  let out = "";
  for (const ch of s) {
    out = out + ch + "|";
  }
  return out;
}

/** The increment of a string-typed value: a numeric string becomes a number, anything else NaN. */
export function bumpStringValue(s: string): number {
  let n: any = s;
  n++;
  return n;
}
