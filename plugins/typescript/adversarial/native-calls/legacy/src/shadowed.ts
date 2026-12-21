// The inline helpers resolve Reflect at file scope, including when a
// decorated class is inside a function. A global host tape cannot replace it.
const Reflect = { metadata: () => () => { count++; } };
let count = 0;
function keep(_value: any): void {}
export function shadowed(): number {
  @keep
  class Local { constructor(value: number) {} }
  return count;
}
