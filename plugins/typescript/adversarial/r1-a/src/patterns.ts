// Destructuring, parameters and object literals. One construct per exported function.

/** Object destructuring with a default for a property and a nested pattern with its own default. */
export function destructureNestedDefaults(o: { a?: number; b?: { c?: number } }): number {
  const { a = 1, b: { c = 2 } = {} } = o;
  return a + c;
}

/** Object destructuring with a rest element. */
export function objectRest(o: Record<string, number>): number {
  const { a, ...rest } = o;
  return a + rest.b;
}

/** Array destructuring with an elision (a hole) before the bound element. */
export function arrayHole(xs: number[]): number {
  const [, second] = xs;
  return second;
}

/** Array destructuring with a rest element. */
export function arrayRest(xs: number[]): number[] {
  const [head, ...tail] = xs;
  return tail.length === 0 ? [head] : tail;
}

/** A parameter with a default value, used when the argument is `undefined`. */
export function defaultParam(x: number = 3): number {
  return x * 2;
}

/** A rest parameter collecting the remaining arguments. */
export function restParam(...xs: number[]): number {
  return xs.length;
}

/** An object literal with a spread of another object. */
export function objectSpreadLiteral(o: Record<string, number>): Record<string, number> {
  return { ...o, z: 1 };
}

/** An object literal with a getter. */
export function getterLiteral(n: number): { readonly value: number } {
  return {
    get value() {
      return n * 2;
    },
  };
}

/** An object literal with a computed property name. */
export function computedKeyLiteral(k: string): Record<string, number> {
  return { [k]: 1 };
}

/** An object literal with a method, called on the literal. */
export function methodLiteral(n: number): number {
  const o = {
    twice(x: number): number {
      return x * 2;
    },
  };
  return o.twice(n);
}
