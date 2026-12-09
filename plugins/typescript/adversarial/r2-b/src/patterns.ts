// Destructuring and parameter defaults: defaults that refer to earlier bindings, holes, nulls and nesting.

/** A default in a nested pattern refers to a binding of the same pattern that came before it. */
export function defaultsReferEarlier(o: { a?: number; c?: { d?: number } }): number {
  const { a = 1, c: { d = a * 10 } = {} } = o;
  return a + d;
}

/** A default applies only to undefined: null is kept as the value. */
export function nullKeepsNoDefault(o: { a?: number | null }): number {
  const { a = 5 } = o;
  return a === null ? -1 : a;
}

/** An array pattern with an elision, and a default that refers to an element bound before it. */
export function arrayHolesDefaults(xs: number[]): number {
  const [x, , z = x * 10] = xs;
  return x + z;
}

/** A parameter default that refers to an earlier parameter, and a later default that refers to that one. */
export function paramDefaultFromEarlier(x: number, y: number = x * 2, z: number = y + 1): number {
  return x * 100 + y * 10 + z;
}

/** A destructured parameter whose second default refers to the first property. */
export function destructuredParam({ p = 2, q = p + 1 }: { p?: number; q?: number }): number {
  return p * 10 + q;
}

/** A nested array pattern inside an object pattern, with a default for the element and for the whole pair. */
export function nestedArrayDefault(o: { pair?: number[] }): number {
  const { pair: [p0, p1 = p0 + 1] = [] } = o;
  return p0 * 10 + p1;
}
