export function replace() {
  RegExp.prototype.exec = () => null;
}
export function test() { return /a/.test("a"); }
export function globalMatch() { return "a".match(/a/g) === null; }
export function split() { return "a".split(/a/).length; }
export function search() { return "a".search(/a/); }
export function substitute() { return "a".replace(/a/, "b"); }
