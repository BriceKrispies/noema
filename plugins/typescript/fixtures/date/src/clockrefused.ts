// @ts-nocheck
// Negative shape (WG-6978 review): the clock read with an argument. The modelled clock covers only the
// no-argument forms (`new Date()`, `Date.now()`); this form keeps the pure-form refusal
// `js.refused.date-clock` in the census (verified by `noema-ts js-census` on this fixture). It carries
// no agreement case: a refused construct has no reference answer to agree with. `@ts-nocheck` because
// `Date.now` takes no argument in the declarations (the file would otherwise not export at all).

export function nowArg(x: number): number {
  return Date.now(x);
}
