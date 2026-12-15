export function recursive(seed: number): number {
  let state = seed;
  const callback = (depth: number): number => {
    if (depth <= 0) return state;
    return callback(depth - 1);
  };
  const saved = callback;
  state += 3;
  return saved(2);
}

export function identity(seed: number): number {
  let state = seed;
  const callback = (candidate: unknown): number => candidate === callback ? state : -1;
  const saved = callback;
  state += 7;
  return saved(saved);
}

function eager(read: () => () => number): () => number {
  return read();
}

export function early(): number {
  const callback: () => number = eager(() => callback);
  return callback();
}

export function earlyTypeof(): string {
  // @ts-expect-error Even typeof throws inside the binding's temporal dead zone.
  const kind = typeof callback;
  const callback = (candidate: unknown): boolean => candidate === callback;
  return kind;
}

export function overwrite(): boolean {
  const callback = (candidate: unknown): boolean => callback === candidate;
  // @ts-expect-error JavaScript throws on the attempted assignment.
  callback = () => false;
  return callback(callback);
}
