// Negative: dynamic import and import.meta are host-defined and refused by name.
export async function loadLater(): Promise<unknown> {
  return import("./impl.js");
}

export function here(): string {
  return import.meta.url;
}
