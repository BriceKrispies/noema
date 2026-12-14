// Iteration over a host collection (WG-6977): `for (const el of root.querySelectorAll("a"))` directly, through a
// local bound from the call, with a `break` that stops the walk, and over a host global. The host's answers are the
// recorded elements (`[iter, h]` answered as an array value on both sides).
export function countHost(root: ParentNode): number {
  let n = 0;
  for (const el of root.querySelectorAll("a")) {
    n += el.childElementCount;
  }
  return n;
}

export function countLocal(root: ParentNode): number {
  const list = root.querySelectorAll("a");
  let n = 0;
  for (const el of list) {
    n += el.childElementCount;
  }
  return n;
}

export function takeHost(root: ParentNode): number {
  let n = 0;
  for (const el of root.querySelectorAll("a")) {
    n += el.childElementCount;
    if (n >= 10) {
      break;
    }
  }
  return n;
}

declare const spareList: NodeListOf<HTMLElement>;

export function countSpare(): number {
  let n = 0;
  for (const el of spareList) {
    n += el.childElementCount;
  }
  return n;
}
