// `Promise.resolve(v)` (WG-6752) and the promise reactions (WG-6976): settled promises, `then`/`catch`/`finally`
// reactions adopted through promise resolution, and `Promise.all`. An object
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

// `then`: a fulfilment handler's value, a chain, adoption of a returned promise, a rejection handler
export async function thenValue(n: number): Promise<number> {
  return await Promise.resolve(n + 1).then((v) => v * 10);
}

export async function thenChain(n: number): Promise<number> {
  return await Promise.resolve(n).then((v) => v + 1).then((v) => v * 2);
}

export async function thenReject(n: number): Promise<number> {
  const p: Promise<number> = n >= 0 ? Promise.resolve(n) : Promise.reject(new Error('neg'));
  return await p.then((v) => v + 100, () => -1);
}

export async function adoptPromise(n: number): Promise<number> {
  return await Promise.resolve(n).then((v) => Promise.resolve(v * 2 + 1));
}

export async function thenParam(p: Promise<number>): Promise<number> {
  return await p.then((v) => v * 3, () => -1);
}

function inc(v: number): number {
  return v + 1;
}

async function asyncInc(n: number): Promise<number> {
  return n + 1;
}

// a handler named by a function of the program, on a promise an async function answers
export async function thenNamed(n: number): Promise<number> {
  return await asyncInc(n).then(inc);
}

// `catch`: a rejection recovered, a handler's throw turned into the derived rejection
export async function catchValue(n: number): Promise<number> {
  const p: Promise<number> = n >= 0 ? Promise.resolve(n) : Promise.reject('bad');
  return await p.catch(() => -7);
}

export async function catchThrow(n: number): Promise<number> {
  const message = await Promise.resolve(n)
    .then(() => {
      throw new Error('boom');
    })
    .catch((e) => (e instanceof Error ? e.message.length : 0));
  return message;
}

// `finally`: run on either settlement; its throw replaces the settlement
export async function finallyValue(n: number): Promise<number> {
  let seen = 0;
  const v = await Promise.resolve(n).finally(() => {
    seen = 1;
  });
  return v + seen;
}

export async function finallyThrow(n: number): Promise<number> {
  try {
    return await Promise.resolve(n).finally(() => {
      throw new Error('fin');
    });
  } catch {
    return -3;
  }
}

// `Promise.all`: values in iteration order, a plain element fulfilled, the first rejection kept
export async function allValues(): Promise<number> {
  const [a, b, c] = await Promise.all([Promise.resolve(1), Promise.resolve(2), 3]);
  return a + b + c;
}

export async function allOrder(): Promise<string> {
  const vs = await Promise.all([Promise.resolve('x'), Promise.resolve('y'), Promise.resolve('z')]);
  return vs.join('-');
}

export async function allReject(): Promise<number> {
  try {
    await Promise.all([Promise.resolve(1), Promise.reject(new Error('no')), Promise.resolve(3)]);
    return 0;
  } catch {
    return -9;
  }
}

export async function allFirstReject(): Promise<string> {
  try {
    await Promise.all([Promise.reject('first'), Promise.reject('second')]);
    return 'none';
  } catch (e) {
    return String(e);
  }
}

export async function allPure(a: number, b: number): Promise<number> {
  const vs = await Promise.all([asyncInc(a), asyncInc(b)]);
  return vs[0] * 10 + vs[1];
}

// negative: `then` on a thenable object: its `then` would be called through a promise job (refused by name)
export async function thenThenable(): Promise<number> {
  const p = new Later() as unknown as Promise<number>;
  return await p.then((v) => v + 1);
}
