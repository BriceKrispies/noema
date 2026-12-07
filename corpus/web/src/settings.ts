// Settings values are text; each reader parses its own way (CONTRACT.md).

export interface FeatureFlags {
  wasmQuote: boolean;
  legacyQuote: boolean;
}

export const DEFAULT_FLAGS = { wasmQuote: true, legacyQuote: false } satisfies FeatureFlags;

export function parseFlags(text: string | undefined): FeatureFlags {
  if (!text) {
    return { ...DEFAULT_FLAGS };
  }
  const raw: any = JSON.parse(text);
  return { ...DEFAULT_FLAGS, ...raw };
}

export function weekendDays(text: string): ReadonlySet<number> {
  const days = text
    .split(",")
    .map((s) => Number(s.trim()))
    .filter((n) => Number.isInteger(n) && n >= 0 && n <= 6);
  return new Set(days);
}
