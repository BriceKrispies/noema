// `delete` of a property and `in` through the heap (WG-6634d). `delete` of an absent property answers true; `in` is
// HasProperty, own properties and the prototype chain.

export function hasKey(k: number, o: { [key: string]: number }): boolean {
  return k in o;
}

export function hasAfterDelete(o: { a?: number }): boolean {
  delete o.a;
  return "a" in o;
}

export function delValue(o: { a?: number }): boolean {
  return delete o.a;
}

export function delAt(o: { [key: string]: number }, k: number): number {
  delete o[k];
  return o[k] === undefined ? 1 : 0;
}

export function delFields(o: { a?: number; b?: number }): number {
  delete o.a;
  return (o.a === undefined ? 10 : 0) + (o.b === undefined ? 0 : o.b);
}

// A built-in member of Object.prototype is not an own property of the object; the model does not hold those, so `in`
// refuses this case rather than answer.
export function hasStr(k: string, o: { [key: string]: number }): boolean {
  return k in o;
}
