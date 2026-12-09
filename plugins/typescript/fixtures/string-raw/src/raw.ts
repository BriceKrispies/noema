// String.raw (WG-6641): the raw text of the template (the backslash of \n stays two characters) with each substitution.

export function rawNewline(x: number): string {
  return String.raw`a\n${x}b`;
}

export function rawPlain(): string {
  return String.raw`plain\t`;
}

export function rawNested(x: number): string {
  return String.raw`${x}${x}`;
}
