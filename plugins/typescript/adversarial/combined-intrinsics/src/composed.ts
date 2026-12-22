// A fresh array carries captures and metadata. Array.from is shallow, while
// WeakMap keys and the match object's identity must survive a later mutation.
export function composed() {
  const first = /(a)(b)?/.exec("za");
  const other = /(a)(b)?/.exec("za");
  if (!first || !other) return false;
  const saved = new WeakMap<object, number>();
  saved.set(first, first.index);
  const copy = Array.from([first, other]);
  copy[0][1] = "changed";
  return copy[0] === first && copy[1] === other && first !== other &&
    first[1] === "changed" && first[2] === undefined && other[1] === "a" &&
    saved.get(copy[0]) === 1 && !saved.has(copy[1]);
}
