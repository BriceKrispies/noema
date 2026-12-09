import { events, note, stamp, shared, undoNote } from "./log.js";
import { bTotal } from "./b.js";

note("main");

/** The events the top-level statements of the modules recorded, in the order the modules were evaluated. */
export function startOrder(): string {
  return events.join(",");
}

/** A live binding: the importer reads the exporter's `stamp` after the exporter reassigns it. */
export function probe(name: string): string {
  const before = stamp;
  note(name);
  const joined = events.join(",");
  const during = joined + "/" + stamp;
  undoNote();
  const after = events.join(",");
  return before + "|" + during + "|" + after + "/" + stamp;
}

export function stampNow(): number {
  const t = bTotal();
  return stamp + t;
}

/** An exported object changed from another module than the one that declares it. */
export function relabel(extra: number): string {
  shared.hits = extra;
  const r = shared.label + shared.hits;
  shared.hits = 0;
  return r;
}
