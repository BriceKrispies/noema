// A join of an array of values mapped from an array (WG-6641): the join is of the array a map answers, with a literal
// separator, in a pure function and in a heap-threading one.

export function lengthsJoined(rows: number[][]): string {
  return rows.map((row) => row.length).join("-");
}

export function lengthsHeap(o: { n: number }, rows: number[][]): string {
  o.n = rows.length;
  return rows.map((row) => row.length).join(";") + o.n;
}

export function innerJoined(rows: number[][]): number {
  return rows.map((row) => row.join(",")).length;
}

export function innerMapJoin(rows: number[][]): number {
  return rows.map((row) => row.map((c) => String(c)).join(",")).length;
}

export function nestedMapOnly(rows: number[][]): number[] {
  return rows.map((row) => row.map((c) => String(c)).length);
}
