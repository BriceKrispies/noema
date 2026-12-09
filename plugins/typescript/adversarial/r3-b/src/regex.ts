// Regular expressions written inline, so that each method call is over a regex literal the translator reads
// (JsRegex.lean): test, search, split, match with g, and replace with a template or a function. Each function probes
// one edge of the dialect: empty matches, lastIndex advance, sticky, template escapes, captures that do not
// participate, quantified groups, anchors, lookahead, backreferences, surrogate pairs.

/** Global replace of a pattern that matches the empty string: the empty match is replaced at every position, the
 * end included. */
export function emptyGlobalReplace(s: string): string {
  return s.replace(/x*/g, "-");
}

/** Global match of a pattern that matches the empty string and a non-empty run: the empty matches are returned. */
export function emptyGlobalMatch(s: string): string[] | null {
  return s.match(/a*/g);
}

/** A sticky test on a fresh literal: the match must start at index 0. */
export function stickyTestFresh(s: string): boolean {
  return /a/y.test(s);
}

/** Global and sticky replace: only the run of matches that starts at index 0 is replaced. */
export function stickyGlobalReplace(s: string): string {
  return s.replace(/a/gy, "x");
}

/** search with a sticky pattern: only a match at index 0 counts, so a later match gives -1. */
export function stickySearch(s: string): number {
  return s.search(/b/y);
}

/** split with a pattern that matches the empty string: the empty input gives no pieces, not one empty piece. */
export function splitEmptyInput(s: string): string[] {
  return s.split(/x*/);
}

/** split with a lazy pattern that matches the empty string at every position. */
export function lazySplit(s: string): string[] {
  return s.split(/a*?/);
}

/** split with a greedy pattern that can match the empty string at the start and at the end. */
export function greedySplit(s: string): string[] {
  return s.split(/a*/);
}

/** split with the sticky flag: the flag does not change the pieces. */
export function stickySplit(s: string): string[] {
  return s.split(/,/y);
}

/** split with a pattern of one unit: a surrogate pair is two units, so the astral character gives two empty pieces. */
export function splitDotUnits(s: string): string[] {
  return s.split(/./);
}

/** Replacement template with $&: the whole match is copied, inside brackets. */
export function replaceAmpersandBrackets(s: string): string {
  return s.replace(/b+/, "[$&]");
}

/** Replacement template with $$: each becomes one dollar sign, and the match is not copied. */
export function replaceDollarEscape(s: string): string {
  return s.replace(/b/g, "$$");
}

/** Replacement template $10 with one group: the two-digit reference is not a group, so it is $1 then a zero. */
export function replaceOverflowGroup(s: string): string {
  return s.replace(/(a)/, "$10");
}

/** Replacement template $0 with a group present: $0 is not a reference and stays literal. */
export function replaceZeroGroup(s: string): string {
  return s.replace(/(a)/g, "$0");
}

/** Replacement template $01 names group 1 (two digits), and $2 names group 2. */
export function replaceLeadingZeroGroup(s: string): string {
  return s.replace(/(a)(b)/, "[$01$2]");
}

/** Replacement template over a group that does not participate: the reference is the empty string. */
export function replaceNonParticipating(s: string): string {
  return s.replace(/(x)?(a)/, "[$1|$2]");
}

/** Replacement function with no parameters: its result is inserted as text, so a $& in it is not expanded. */
export function replaceZeroArgCallback(s: string): string {
  return s.replace(/b/, () => "$&");
}

/** Replacement function over an empty-matching global pattern: it is called once per empty match. */
export function replaceEmptyCallback(s: string): string {
  return s.replace(/x*/g, (m: string) => "<" + m + ">");
}

/** Replacement function that returns a number: the result is converted with ToString. */
export function replaceNumberResult(s: string): string {
  return s.replace(/b+/g, (m: string): any => m.length);
}

/** Replacement function that returns undefined: the text "undefined" is inserted. */
export function replaceUndefinedResult(s: string): string {
  return s.replace(/b/g, (m: string): any => undefined);
}

/** match with g ignores the groups: only the whole matches are returned. */
export function matchGlobalGroups(s: string): string[] | null {
  return s.match(/(a)(b)/g);
}

/** search for a pattern that matches nothing: -1. */
export function searchNoMatch(s: string): number {
  return s.search(/z/);
}

/** A dot over a surrogate pair without the u flag: each code unit is a separate character. */
export function replaceDotAstral(s: string): string {
  return s.replace(/./g, "x");
}

/** A backreference to a group that did not participate matches the empty string. */
export function backrefUndefinedGroup(s: string): boolean {
  return /(a)?\1b/.test(s);
}

/** A quantified group resets its captures on each iteration: after a b-iteration the first group is undefined. */
export function quantifiedGroupReset(s: string): string {
  return s.replace(/(?:(a)|b)*/, "[$1]");
}

/** A positive lookahead consumes nothing: the b stays in the output. */
export function lookaheadKeepsNext(s: string): string {
  return s.replace(/a(?=b)/g, "X");
}

/** A negative lookahead at the end of the input. */
export function negativeLookaheadEnd(s: string): string {
  return s.replace(/a(?!b)/g, "X");
}

/** A caret without the m flag matches only at the start of the input. */
export function caretNoMultiline(s: string): string {
  return s.replace(/^a/g, "X");
}

/** A caret with the m flag matches after each line terminator, including U+2028. */
export function caretMultiline(s: string): string {
  return s.replace(/^a/gm, "X");
}

/** A dot without the s flag does not match a line terminator. */
export function dotNoDotAll(s: string): string {
  return s.replace(/a.b/g, "X");
}

/** A dot with the s flag matches a line terminator. */
export function dotWithDotAll(s: string): string {
  return s.replace(/a.b/s, "X");
}

/** A lazy quantifier stops at the first closing angle bracket. */
export function lazyStripTags(s: string): string {
  return s.replace(/<.+?>/g, "");
}

/** A dollar sign without the m flag matches only at the very end, after a final line feed. */
export function dollarAtEnd(s: string): string {
  return s.replace(/$/, "!");
}

/** A word boundary: the letters must be whole words, and an underscore is a word character. */
export function wordBoundaryWhole(s: string): string {
  return s.replace(/\bab\b/g, "X");
}

/** An empty class matches nothing. */
export function emptyClassNever(s: string): string {
  return s.replace(/[]/g, "x");
}

/** A negated empty class matches every code unit. */
export function negatedEmptyClassAll(s: string): string {
  return s.replace(/[^]/g, "y");
}

/** The escape \b inside a class is the backspace character, not a word boundary. */
export function backspaceClass(s: string): string {
  return s.replace(/[\b]/g, "B");
}

/** Hexadecimal and control escapes: \x41 is A and \cJ is the line feed. */
export function hexAndControlEscapes(s: string): string {
  return s.replace(/\x41\cJ/g, "Y");
}

/** The escape \0 is the NUL character when no digit follows. */
export function nulEscape(s: string): string {
  return s.replace(/\0/g, "N");
}

/** An escaped slash twice: the pattern is two slashes. */
export function escapedSlashes(s: string): string {
  return s.replace(/\/\//g, "x");
}

/** Alternation takes the first alternative that matches, not the longest. */
export function alternationFirst(s: string): string {
  return s.replace(/a|ab/, "X");
}
