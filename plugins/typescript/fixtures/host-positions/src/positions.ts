// Host accesses in positions the translation sequences (WG-6643): a host write whose value is a call that may throw, and a
// parameter default that reads a host global.
function label(n: number): string {
  if (n < 0) {
    throw new Error("negative");
  }
  return "n=" + n;
}

export function writeLabel(el: HTMLElement, n: number): string {
  el.title = label(n);
  return "ok";
}

export function countIn(root: ParentNode = document): number {
  return root.childElementCount;
}
