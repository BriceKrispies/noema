// Tagged templates (WG-6634d): the tag is called with the cooked strings of the template (an array) and then each
// substitution. A tag that reads `.raw` is refused by name, since the raw strings are not modelled.

export function tag(s: readonly string[], a: number): number {
  return s.length * 100 + a;
}

export function plain(s: readonly string[]): number {
  return s.length * 10 + s[0].length;
}

export function escaped(s: readonly string[]): number {
  return s[0].length;
}

export function useTag(x: number): number {
  return tag`ab${x}c`;
}

export function usePlain(): number {
  return plain`plain`;
}

export function useEscaped(): number {
  return escaped`a\nb`;
}

export function usesRaw(s: TemplateStringsArray, n: number): number {
  return s.raw.length;
}

export function useRaw(): number {
  return usesRaw`x${1}y`;
}
