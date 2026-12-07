// Widget selection. resolveWidgetName is pure (no DOM, no side effects) so the compiled
// module can be imported in node; loadWidget is the browser path that imports the module.
import type { WidgetModule } from "./types.js";

export const WIDGET_NAMES: readonly string[] = ["basic-card", "laser-panel", "heavy-gauge"];

/** A NULL or unknown name falls back to defaultName. */
export function resolveWidgetName(
  name: string | null,
  available: readonly string[],
  defaultName: string,
): string {
  if (name === null) {
    return defaultName;
  }
  return available.includes(name) ? name : defaultName;
}

export async function loadWidget(
  requested: string | null,
  defaultName: string,
): Promise<{ name: string; module: WidgetModule }> {
  const name = resolveWidgetName(requested, WIDGET_NAMES, defaultName);
  if (requested !== null && name !== requested) {
    console.warn(`widget "${requested}" does not exist; using "${name}"`);
  }
  try {
    return { name, module: (await import(`./${name}.js`)) as WidgetModule };
  } catch (err) {
    console.warn(`widget "${name}" failed to load; using basic-card`, err);
    return { name: "basic-card", module: (await import("./basic-card.js")) as WidgetModule };
  }
}
