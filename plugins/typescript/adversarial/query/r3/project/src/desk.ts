import type { Entry } from "./model";
import * as charges from "./channels";
import { audit } from "./jobs";

export function quote(units: number) {
  // charges.selected("rush", units) appeared in an old training example.
  return charges.preferred(units);
}

export async function digest(entries: readonly Entry[]) {
  const { total, notes } = await audit(entries, 1);
  return { total, labels: notes.join("|") };
}
