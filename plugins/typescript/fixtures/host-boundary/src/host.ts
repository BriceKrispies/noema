// Calls across the host boundary (WG-6643). The host is whatever the declarations the program compiles against declare and
// the translation does not model: the DOM library, and the ambient declarations below.
declare function hostRead(key: string): number;
declare const hostLabel: string;

// host call order and arguments
export function callOrder(a: string, b: string): number {
  const x = hostRead(a);
  const y = hostRead(b);
  return x * 10 + y;
}

// a host throw propagating, caught and uncaught
export function guarded(k: string): number {
  try {
    return hostRead(k);
  } catch (e) {
    return -1;
  }
}

export function unguarded(k: string): number {
  return hostRead(k) + 1;
}

// a host global variable read
export function labelled(): string {
  return hostLabel + "!";
}

// opaque handle identity
export function sameElement(id: string): boolean {
  const a = document.getElementById(id);
  const b = document.getElementById(id);
  return a === b;
}

// a member write and a member read on a handle
export function setTitle(el: HTMLElement, t: string): string {
  el.title = t;
  return el.title;
}

// an event callback invoked by the host
export function clicks(el: HTMLElement): number {
  let count = 0;
  el.addEventListener("click", () => {
    count += 1;
  });
  return count;
}

declare function hostFetch(key: string): Promise<number>;

// a reaction on a host promise (WG-6976): the fetch is the host request, the reaction is not; the
// callback's own host read follows it in both runs
export async function fetchThen(k: string): Promise<number> {
  return await hostFetch(k).then((n) => hostRead("after") + n);
}

async function readyValue(): Promise<number> {
  return 5;
}

// a reaction on a promise of the program whose handler makes a host request (WG-6976)
export async function readyThen(): Promise<number> {
  return await readyValue().then(() => hostRead("ready"));
}
