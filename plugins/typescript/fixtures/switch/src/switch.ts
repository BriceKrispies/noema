// `switch` with fallthrough (WG-6634d): the clause the tests select runs and every clause after it runs until a `break`;
// `default` takes part in fallthrough where it stands. A `continue` in a switch inside a loop passes through the switch.

export function sw(x: number): number {
  let r = 0;
  switch (x) {
    case 1:
      r = r + 1;
    case 2:
      r = r + 10;
      break;
    case 3:
      r = r + 100;
    default:
      r = r + 1000;
      break;
    case 4:
      r = r + 5;
  }
  return r;
}

export function fall(x: number): number {
  let r = 0;
  switch (x) {
    case 1:
      r = r + 1;
    default:
      r = r + 100;
    case 4:
      r = r + 5;
  }
  return r;
}

export function loopSw(n: number): number {
  let s = 0;
  for (let i = 0; i < n; i++) {
    switch (i) {
      case 1:
        continue;
      case 2:
        s = s + 10;
        break;
      default:
        s = s + 1;
    }
    s = s + 100;
  }
  return s;
}

export function ret(x: number): number {
  switch (x) {
    case 1:
      return 7;
    default:
      return 8;
  }
}
