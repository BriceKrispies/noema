function leaf(n: number): number {
  switch (n) {
    case 0:
      const local = 41;
      return local;
    default:
      return 17;
  }
}

function via(n: number) { return leaf(n); }
export function firstCaller() { return via(0); }
export function secondCaller() { return via(1); }
