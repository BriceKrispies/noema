// `Promise.resolve(v)` (WG-6752): a promise of the value, as a field initialiser and in an async function. An object
// without `then` is fulfilled with the object itself; a promise is answered as it is.

class Box {
  constructor(readonly v: number) {}
}

class Holder {
  readonly ready: Promise<Box> = Promise.resolve(new Box(7));
  readonly label: Promise<string> = Promise.resolve('box');
}

export async function fieldValue(): Promise<number> {
  const h = new Holder();
  const b = await h.ready;
  return b.v + (await h.label).length;
}

export async function primitive(n: number): Promise<number> {
  const p = Promise.resolve(n * 2);
  return (await p) + 1;
}

export async function same(): Promise<number> {
  const p = Promise.resolve(Promise.resolve(5));
  return await p;
}

export async function nothing(): Promise<boolean> {
  const v = await Promise.resolve();
  return v === undefined;
}

class Later {
  then(done: (v: number) => void): void {
    done(9);
  }
}

// negative: an object with `then` is adopted through a promise job, which the model does not run (refused by name)
export async function thenable(): Promise<number> {
  return await Promise.resolve(new Later() as unknown as number);
}
