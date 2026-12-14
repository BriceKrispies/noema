// String methods taking a regular expression (WG-6981): the modelled matcher of `TypeScriptPlugin.JsRegex`.
// The last two functions are outside the subset and refuse by name (no cases for them).

const ESCAPES: Record<string, string> = { "&": "&amp;", "<": "&lt;" };

export function escapeAmp(s: string): string {
  return s.replace(/[&<]/g, (ch) => ESCAPES[ch]);
}

export function stripHash(s: string): string {
  return s.replace(/^#/, "");
}

export function trimMillis(s: string): string {
  return s.replace(/\.\d{3}Z$/, "Z");
}

export function shout(s: string): string {
  return s.replace(/"/g, '""');
}

export function findDigits(s: string): number {
  return s.search(/\d+/);
}

export function words(s: string): string[] {
  return s.split(/\s+/);
}

export function caseInsensitive(s: string): boolean {
  return /abc/i.test(s);
}

export function lookbehind(s: string): boolean {
  return /(?<=x)y/.test(s);
}

export function viaCtor(s: string): boolean {
  return new RegExp("abc").test(s);
}
