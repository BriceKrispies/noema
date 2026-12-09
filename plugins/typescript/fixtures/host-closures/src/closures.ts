// Closures and methods that make host requests (WG-6643): called through the invoker with the host effect, so only the
// functions that reach them are host-relative.
declare function hostRead(key: string): number;

export function viaLocal(k: string): number {
  const read = (s: string) => hostRead(s);
  return read(k) * 10 + read(k + "!");
}

export function viaObject(k: string): number {
  const api = {
    load(s: string): number {
      return hostRead(s) + 1;
    },
    twice: (x: number) => x * 2,
  };
  return api.twice(api.load(k));
}

export function pureLocal(x: number): number {
  const inc = (y: number) => y + 1;
  return inc(inc(x));
}

// a callback the host calls that itself makes a request
export function listen(el: HTMLElement): number {
  let total = 0;
  el.addEventListener("tick", () => {
    total += hostRead("tick");
  });
  return total;
}

// a built-in that calls back a closure that makes host requests
export function mapRead(keys: string[]): number[] {
  return keys.map((k) => hostRead(k));
}

export function eachSum(keys: string[]): number {
  let sum = 0;
  keys.forEach((k) => {
    sum += hostRead(k);
  });
  return sum;
}

export function sortedPure(xs: number[]): number[] {
  return xs.slice().sort((a, b) => a - b);
}

// a built-in's callback that makes host requests, spread into a host call
export function fillCells(row: HTMLElement, names: string[]): number {
  row.replaceChildren(
    ...names.map((name) => {
      const cell = document.createElement("td");
      cell.textContent = name;
      return cell;
    }),
  );
  return names.length;
}
