// S1 (WG-6979 resubmission): `var` instantiation pre-defines the binding, so the no-initialiser declaration
// statement must not clobber an earlier assignment.
x = 5;
var x: number;

export function getX(): number {
  return x;
}
