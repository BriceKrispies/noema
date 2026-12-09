// Strings, template literals, tagged templates and string truthiness. One construct per exported function.

/** `<` on two strings: comparison by UTF-16 code units. */
export function lessThanStrings(a: string, b: string): boolean {
  return a < b;
}

/** A template literal with a number substitution. */
export function templateWithFraction(x: number): string {
  return `v=${x}`;
}

/** A template literal with two string substitutions and a non-ASCII literal part. */
export function templateOfStrings(a: string, b: string): string {
  return `${a}-${b}`;
}

/** A user-defined tag function applied to a template literal. */
function tag(strings: TemplateStringsArray, ...vals: number[]): string {
  return strings.join("|") + vals.join(",");
}

/** A tagged template whose tag is a function declared in the module. */
export function taggedUser(x: number): string {
  return tag`a${x}b`;
}

/** The tag `String.raw`, which keeps the backslash of `\n` as two characters. */
export function stringRawNewline(x: number): string {
  return String.raw`a\n${x}`;
}

/** `slice` on a string whose first code point is a surrogate pair: the cut falls inside it. */
export function sliceSurrogatePair(s: string): string {
  return s.slice(0, 1);
}

/** The method `substring`, a legacy alias of `slice` with swapped bounds. */
export function substringLegacy(s: string): string {
  return s.substring(0, 1);
}

/** The method `trimStart`, which is not a modelled string method. */
export function trimStartHost(s: string): string {
  return s.trimStart();
}

/** The method `repeat`, which is not a modelled string method. */
export function repeatHost(s: string, n: number): string {
  return s.repeat(n);
}

/** The method `indexOf` on a string with a surrogate in the search text. */
export function indexOfText(s: string, t: string): number {
  return s.indexOf(t);
}

/** The method `replaceAll` with a string pattern. */
export function replaceAllText(s: string): string {
  return s.replaceAll("a", "b");
}

/** `||` with a string operand: the truthiness of a string value decides the result. */
export function orDefaultString(s: string | undefined): string {
  return s || "default";
}

/** The conditional operator on a string: `""` is false, any other string is true. */
export function ternaryString(s: string): number {
  return s ? 1 : 0;
}

/** Spread of a string into an array literal: one element per code point. */
export function spreadString(s: string): string[] {
  return [...s];
}
