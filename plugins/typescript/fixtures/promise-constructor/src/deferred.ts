// Constructor settlement and later host turns are observed separately (WG-7056).
export function firstSettlement(rejectFirst: boolean): Promise<number> {
  return new Promise<number>((resolve, reject) => {
    if (rejectFirst) {
      reject(7);
      resolve(11);
      reject(23);
    } else {
      resolve(11);
      reject(7);
      resolve(23);
    }
  });
}

export function executorThrows(): Promise<number> {
  try {
    return new Promise<number>(() => { throw 17; });
  } catch {
    return Promise.resolve(-1);
  }
}

export function throwAfterResolve(): Promise<number> {
  return new Promise<number>(resolve => {
    resolve(5);
    throw 17;
  });
}

declare function listen(ready: (value: number) => void, failed: (reason: number) => void): void;
declare function mark(): void;

export function scheduled(): Promise<number> {
  const promise = new Promise<number>((resolve, reject) => {
    listen(value => resolve(value + 2), reject);
  });
  mark();
  return promise;
}

export async function awaited(): Promise<number> {
  const value = await scheduled();
  return value * 3;
}

export async function adopted(): Promise<number> {
  return scheduled();
}

async function child(trace: number[]): Promise<number> {
  trace.push(1);
  const value = await Promise.resolve(4);
  trace.push(value);
  return value + 1;
}

export async function nestedOrder(): Promise<number[]> {
  const trace: number[] = [];
  const pending = child(trace);
  trace.push(2);
  const result = await pending;
  trace.push(result);
  return trace;
}

async function recordAwait(pending: Promise<number>, trace: number[]): Promise<void> {
  await pending;
  trace.push(2);
}

export async function registrationOrder(): Promise<number[]> {
  const trace: number[] = [];
  const pending = scheduled();
  pending.then(() => { trace.push(1); });
  recordAwait(pending, trace);
  const last = pending.then(() => { trace.push(3); });
  trace.push(0);
  await last;
  return trace;
}

export async function pendingChain(): Promise<number[]> {
  const trace: number[] = [];
  const done = scheduled()
    .then(value => { trace.push(1); return value + 1; })
    .catch((reason: number) => { trace.push(2); return reason + 4; })
    .finally(() => { trace.push(3); });
  trace.push(0);
  const value = await done;
  trace.push(value);
  return trace;
}

export async function aggregate(): Promise<number[]> {
  const first = scheduled();
  const second = scheduled();
  return await Promise.all([first, second]);
}

async function twice(): Promise<void> {
  await 0;
  await 0;
}

export async function consecutive(): Promise<number[]> {
  const trace: number[] = [];
  const resumed = twice().then(() => { trace.push(3); });
  const other = Promise.resolve(0)
    .then(() => { trace.push(1); })
    .then(() => { trace.push(2); })
    .then(() => { trace.push(4); });
  await resumed;
  await other;
  return trace;
}

export async function rejectedAwait(): Promise<number[]> {
  const trace: number[] = [];
  try {
    await Promise.reject(7);
    trace.push(-1);
  } catch (reason) {
    trace.push(reason as number);
    await 0;
    trace.push(8);
  } finally {
    trace.push(9);
  }
  return trace;
}

export function syncTurn(): number[] {
  const trace: number[] = [];
  Promise.resolve(1).then(n => { trace.push(n); mark(); });
  trace.push(0);
  return trace;
}
