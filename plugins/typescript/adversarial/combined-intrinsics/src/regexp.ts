export function replace() {
  RegExp.prototype.exec = () => null;
}
export function test() { return /a/.test("a"); }
export function globalMatch() { return "a".match(/a/g) === null; }
export function split() { return "a".split(/a/).length; }
export function search() { return "a".search(/a/); }
export function substitute() { return "a".replace(/a/, "b"); }

// Exercise the same translated callees on both sides of a prototype write.
// Restore before observing the original methods or returning to the driver.
export function changed() {
  const original = RegExp.prototype.exec;
  let patched = false;
  try {
    replace();
    patched = !test() && globalMatch() && split() === 1 && search() === -1 && substitute() === "a";
  } finally {
    RegExp.prototype.exec = original;
  }
  return patched && test() && !globalMatch() && split() === 2 && search() === 0 && substitute() === "b";
}
