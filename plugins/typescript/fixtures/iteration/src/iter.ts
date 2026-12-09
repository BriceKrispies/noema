// The iteration protocol, generators and Error objects (WG-6638): generators with early exit and finally, yield*
// delegation, sent values, return values, user iterables in for-of, spread and destructuring with IteratorClose, and
// classes that extend Error.

function* count(n: number): Generator<number> {
  for (let i = 0; i < n; i++) {
    yield i;
  }
}

export function sumGenerator(n: number): number {
  let s = 0;
  for (const v of count(n)) {
    s += v;
  }
  return s;
}

function* naturals(): Generator<number> {
  let i = 0;
  while (true) {
    yield i++;
  }
}

// An endless generator stopped by `break`: the loop closes it.
export function takeNaturals(limit: number): number {
  let s = 0;
  for (const v of naturals()) {
    if (v > limit) {
      break;
    }
    s += v;
  }
  return s;
}

function* withFinally(log: string[]): Generator<number> {
  try {
    yield 1;
    yield 2;
    yield 3;
  } finally {
    log.push("cleanup");
  }
}

// Early exit: `break` calls the generator's return(), which runs the finally block.
export function earlyExit(limit: number): string[] {
  const log: string[] = [];
  for (const v of withFinally(log)) {
    log.push("v" + String(v));
    if (v >= limit) {
      break;
    }
  }
  return log;
}

// A generator that is not suspended inside the try when return() arrives does not run the finally block.
export function returnBeforeStart(): string[] {
  const log: string[] = [];
  const g = withFinally(log);
  const r = g.return(7);
  log.push(String(r.done) + ":" + String(r.value));
  const n = g.next();
  log.push(String(n.done) + ":" + String(n.value));
  return log;
}

export function returnWhileSuspended(): string[] {
  const log: string[] = [];
  const g = withFinally(log);
  g.next();
  const r = g.return(9);
  log.push(String(r.done) + ":" + String(r.value));
  return log;
}

function* two(): Generator<number, string, undefined> {
  yield 1;
  yield 2;
  return "end";
}

// Return values: the value of the final next() result.
export function returnValue(): string {
  const g = two();
  const out: string[] = [];
  let r = g.next();
  while (!r.done) {
    out.push(String(r.value));
    r = g.next();
  }
  out.push("done=" + String(r.value));
  return out.join(",");
}

function* inner(): Generator<number, string, undefined> {
  yield 10;
  yield 20;
  return "inner";
}

function* outer(): Generator<number, string, undefined> {
  const r = yield* inner();
  yield 30;
  return r + "!";
}

// yield* delegation: the inner values, then the inner return value as the value of the expression.
export function delegation(): string {
  const out: string[] = [];
  const g = outer();
  let r = g.next();
  while (!r.done) {
    out.push(String(r.value));
    r = g.next();
  }
  out.push(String(r.value));
  return out.join(",");
}

function* twice(n: number): Generator<number> {
  yield* count(n);
  yield* count(n);
}

export function delegationForOf(n: number): number[] {
  const out: number[] = [];
  for (const v of twice(n)) {
    out.push(v);
  }
  return out;
}

function* echo(): Generator<number, void, number> {
  let x = yield 0;
  while (x < 3) {
    x = yield x * 10;
  }
}

// Sent values: next(v) is the value of the yield expression.
export function sentValues(): number[] {
  const g = echo();
  const out: number[] = [];
  out.push(g.next(99).value as number);
  out.push(g.next(1).value as number);
  out.push(g.next(2).value as number);
  out.push(g.next(5).done ? -1 : -2);
  return out;
}

function* guarded(): Generator<string, void, undefined> {
  try {
    yield "a";
    yield "b";
  } catch (e) {
    yield "caught:" + String(e);
  } finally {
    yield "finally";
  }
}

// throw() delivers an exception at the yield; the catch and finally blocks run.
export function throwInto(): string[] {
  const g = guarded();
  const out: string[] = [];
  out.push(String(g.next().value));
  out.push(String(g.throw("boom").value));
  out.push(String(g.next().value));
  out.push(String(g.next().done));
  return out;
}

class Range {
  constructor(
    private n: number,
    private log: string[],
  ) {}

  [Symbol.iterator](): Iterator<number> {
    let i = 0;
    const n = this.n;
    const log = this.log;
    return {
      next: (): IteratorResult<number> => (i < n ? { value: i++, done: false } : { value: undefined, done: true }),
      return: (): IteratorResult<number> => {
        log.push("closed");
        return { value: undefined, done: true };
      },
    };
  }
}

// A user iterable in for-of: a break closes the iterator, running to the end does not.
export function userForOf(n: number, limit: number): string[] {
  const log: string[] = [];
  for (const v of new Range(n, log)) {
    log.push(String(v));
    if (v >= limit) {
      break;
    }
  }
  return log;
}

export function userSpread(n: number): string[] {
  const log: string[] = [];
  const xs = [...new Range(n, log)];
  log.push(String(xs.length));
  return log;
}

// Destructuring takes two values and closes the iterator when it has more.
export function userDestructure(n: number): string[] {
  const log: string[] = [];
  const [a, b] = new Range(n, log);
  log.push(String(a) + "," + String(b));
  return log;
}

class Letters {
  *[Symbol.iterator](): Generator<string> {
    yield "x";
    yield "y";
  }
}

export function generatorMethod(): string {
  let s = "";
  for (const ch of new Letters()) {
    s += ch;
  }
  return s;
}

export function spreadGenerator(n: number): number {
  const xs = [...count(n), 100];
  return xs.length * 1000 + xs[xs.length - 2];
}

class ApiFailure extends Error {
  constructor(
    message: string,
    public status: number,
  ) {
    super(message);
  }
}

export function errorSubclass(status: number): string {
  try {
    throw new ApiFailure("bad request", status);
  } catch (e) {
    if (e instanceof ApiFailure) {
      return "api:" + e.message + ":" + String(e.status) + ":" + String(e instanceof Error) + ":" + e.name;
    }
    return "other";
  }
}

export function errorKinds(k: number): string {
  try {
    if (k === 0) {
      throw new TypeError("t");
    }
    if (k === 1) {
      throw new RangeError("r");
    }
    throw new Error("e");
  } catch (e) {
    return (
      String(e instanceof TypeError) + String(e instanceof RangeError) + String(e instanceof Error) + (e as Error).message
    );
  }
}

// A TypeError the translation itself throws is an Error object too.
export function nullRead(o: { x: number } | null): string {
  try {
    return String(o!.x);
  } catch (e) {
    return String(e instanceof TypeError) + String(e instanceof RangeError) + String(e instanceof Error);
  }
}
