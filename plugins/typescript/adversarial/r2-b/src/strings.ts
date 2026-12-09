// Strings on the edges: template text of nullish values, code-unit splitting, padding with a longer filler, and trimming.

/** A template literal renders null and undefined by name. */
export function templateNullish(x: number | null | undefined, s: string): string {
  return `${x}/${s}`;
}

/** split with an empty separator yields UTF-16 code units, so an astral character becomes two lone surrogates. */
export function splitUnits(s: string): string[] {
  return s.split("");
}

/** padStart takes the filler's characters in order and truncates the filler to fit. */
export function padStartFiller(s: string, n: number): string {
  return s.padStart(n, "ab");
}

/** trim removes the whitespace of the WhiteSpace and LineTerminator sets, which include U+00A0 and U+FEFF. */
export function trimBoth(s: string): string {
  return s.trim();
}
