// Both emitted namespaces can mutate the object reachable through the
// same const. Neither the assertion nor a readonly annotation is evidence.
let source = {n: 0};
const disguised = (source as unknown) as number;
const fixed = 13;
export default fixed;
namespace First {
  export const mark = 1;
  source.n = mark;
}
namespace Second {
  export const mark = 2;
  source.n = mark;
}
export function blockedAlias() { return disguised; }
// A proven primitive has no mutable referent. Its independent body still
// cannot be run in a module whose evaluation was refused.
export function blockedEntry() { return fixed; }
