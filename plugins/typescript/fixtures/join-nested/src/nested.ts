// Nested maps in a heap-threading function (WG-6641): which part of the join of a map of a map fails.

export function p1(o: { n: number }, rows: number[][]): number {
  o.n = 1;
  const r = rows.map((row) => row.map((c) => String(c)).length);
  return r.length + o.n;
}

export function p2(o: { n: number }, rows: number[][]): string {
  o.n = 1;
  return rows.map((row) => row.map((c) => String(c)).length).join("-");
}

export function p3(o: { n: number }, rows: number[][]): string {
  o.n = 1;
  return rows.map((row) => row.length).join("-");
}

export function p4(o: { n: number }, rows: number[][]): string {
  o.n = 1;
  return rows.map((row) => row.map((c) => c + 1).length).join("-");
}

export function q1(o: { n: number }, rows: number[][]): string {
  o.n = 1;
  const r = rows.map((row) => row.map((c) => String(c)).length);
  return r.join("-");
}

export function q3(o: { n: number }, rows: number[][]): number {
  o.n = 1;
  return rows.map((row) => row.map((c) => c + 1).length).length + o.n;
}

export function q4(o: { n: number }, rows: number[][]): string {
  o.n = 1;
  return rows.map((row) => { const m = row.map((c) => c + 1); return m.length; }).join("-");
}
