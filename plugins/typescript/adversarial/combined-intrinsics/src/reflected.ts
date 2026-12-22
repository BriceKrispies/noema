export function replace() {
  Reflect.set(Reflect.get([], "constructor"), "from", () => [73]);
}
export function read() {
  return Array.from([5])[0];
}
