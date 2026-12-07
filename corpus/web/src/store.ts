// A small Proxy-based reactive store. Writes notify subscribers when the value changes.

export type Listener<T> = (state: T, key: PropertyKey) => void;

export function createStore<T extends object>(initial: T) {
  const listeners = new Set<Listener<T>>();
  let proxy!: T;
  const handler: ProxyHandler<T> = {
    set(target, key, value) {
      const before = Reflect.get(target, key);
      const ok = Reflect.set(target, key, value);
      if (!Object.is(before, value)) {
        listeners.forEach((fn) => fn(proxy, key));
      }
      return ok;
    },
  };
  proxy = new Proxy({ ...initial }, handler);
  return {
    state: proxy,
    subscribe(fn: Listener<T>): () => void {
      listeners.add(fn);
      return () => {
        listeners.delete(fn);
      };
    },
  };
}
