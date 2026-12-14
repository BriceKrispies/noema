// Tagged templates whose tag makes host requests (WG-6981): the tag is called as an ordinary host-relative
// function of the program, in a module cell, in a checked position, and nested (refused by name there).

export function hostTag(s: readonly string[], v: number): string {
  return document.title + "|" + s[0] + String(v) + s[1];
}

export function useHostTag(v: number): string {
  return hostTag`a${v}b`;
}

const CELL = hostTag`x${7}y`;

export function useCell(): string {
  return CELL;
}

export function plainTag(s: readonly string[], v: number): string {
  return s[0] + String(v) + s[1];
}

export function usePlain(v: number): string {
  return plainTag`p${v}q`;
}

export function nestedHost(v: number): string {
  return ">" + hostTag`a${v}b`;
}
