import type { Audit, Entry } from "./model";
import { selected } from "./channels";
import { counter, describe } from "./flow";

export async function audit(entries: readonly Entry[], start = 0): Promise<Audit> {
  const add = counter(start);
  const result: Audit = { amounts: [], notes: [], total: start };
  for (const entry of entries) {
    await Promise.resolve();
    if (entry.kind === "note") {
      result.notes.push(describe(entry.serial));
      continue;
    }
    const amount = selected(entry.lane, entry.units);
    result.amounts.push(amount);
    result.total = add(amount);
  }
  return result;
}
