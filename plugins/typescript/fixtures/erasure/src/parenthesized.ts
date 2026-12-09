// Parenthesized types: the brackets are type syntax and erased.
export function parenthesized(x: (number)): (number) {
  const y: ((number)) = x;
  return y + 1;
}
