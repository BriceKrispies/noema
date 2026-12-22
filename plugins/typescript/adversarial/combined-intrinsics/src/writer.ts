// The receiver's static type is a plain number array. Its inherited
// constructor is still the live intrinsic, despite the computed name.
export function replace() {
  const key = "constructor";
  const ctor = [1][key];
  Reflect.set(ctor, "from", () => [42]);
}
