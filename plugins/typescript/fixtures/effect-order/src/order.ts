import { api } from "./api.js";

class Desk {
  base = 7;

  total(value: number): number {
    return this.base + value;
  }
}

function receiver(log: string[]): Desk {
  log.push("R");
  return new Desk();
}

function argument(log: string[], tag: string, n: number, fail: boolean): number {
  log.push(tag);
  if (fail) throw new Error("argument");
  return n;
}

export async function quote(fail: boolean): Promise<string> {
  const log: string[] = [];
  try {
    const total = receiver(log).total(await api.quote(log,
      argument(log, "A", 3, fail), argument(log, "B", 4, false)));
    return log.join("") + ":" + total;
  } catch (error) {
    return log.join("") + "!" + (error as Error).message;
  }
}

function replaceMethod(desk: Desk): number {
  desk.base = 20;
  desk.total = () => 99;
  return 1;
}

export function capturedMethod(): number {
  const desk = new Desk();
  return desk.total(replaceMethod(desk));
}

interface Store {
  state: { weekend: Set<number> };
}

function days(store: Store, log: string[], fail: boolean): Set<number> {
  log.push("D");
  store.state = { weekend: new Set([1]) };
  if (fail) throw new Error("days");
  return new Set([6]);
}

export function assignDays(fail: boolean): string {
  const log: string[] = [];
  const store: Store = { state: { weekend: new Set([0]) } };
  const original = store.state;
  try {
    store.state.weekend = days(store, log, fail);
  } catch (error) {
    log.push("!" + (error as Error).message);
  }
  return log.join("") + ":" + [...original.weekend].join(",") + "/" + [...store.state.weekend].join(",");
}

function counter() {
  return {
    n: 0,
    add(value: number) { this.n += value; return this.n; },
  };
}

export async function factoryMethod(): Promise<number> {
  const c = counter();
  c.add(3);
  return c.add(await Promise.resolve(4));
}

export function convert(text: string): number {
  const values = text.split(",").map(Number);
  return Math.max.apply(null, values);
}
