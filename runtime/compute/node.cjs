"use strict";
// One owner per immutable request or checker. Keys locate candidates. The full
// dependency tuple must match before reuse. Only synchronous derivations belong
// here. Never memoize authorization, input validation or publication.
function memo(tel, name, {maxEntries, maxWeight = Infinity, enabled = true, validate = false,
    same = Object.is} = {}) {
  if (!Number.isSafeInteger(maxEntries) || maxEntries < 1 || !(maxWeight > 0))
    throw new RangeError("invalid computation bounds");
  const entries = new Map();
  function matches(old,key,deps) {
    if (!Object.is(key,old.key) || old.deps.length !== deps.length) return false;
    for (let i=0;i<deps.length;i++) {
      if (Object.hasOwn(old.deps,i) !== Object.hasOwn(deps,i) ||
          !Object.is(old.deps[i],deps[i])) return false;
    }
    return true;
  }
  const empty = Object.freeze([]);
  let total = 0;
  // Keep a cursor across evictions. A new keys().next() on every miss
  // repeatedly scans deleted slots at the start of a large Map.
  let cursor;
  let oldest;
  function front() {
    if (oldest === undefined) {
      cursor ??= entries.values();
      oldest = cursor.next().value;
    }
    return oldest;
  }
  const counts = {hit:0, miss:0, invalidate:0, evict:0, bypass:0};
  function remove(key, reason) {
    const old = entries.get(key);
    if (old) {
      if (oldest === old) oldest = undefined;
      entries.delete(key);
      total -= old.weight;
      counts[reason]++;
    }
  }
  return {
    get size() { return entries.size; },
    invalidate(key) { remove(key,"invalidate"); },
    expire(before) {
      // The caller supplies a monotonically increasing generation.
      for (const [k,v] of entries) {
        if (v.generation > before) break;
        remove(k,"evict");
      }
    },
    get(key, deps, derive, weight = 1, generation = 0) {
      if (!enabled) return derive();
      const old = entries.get(key);
      if (old) {
        if (matches(old,key,deps)) {
          if (validate) {
            try {
              const expected = tel.span("compute.reference."+name,derive);
              if (expected && typeof expected.then === "function") throw new TypeError("async derivation");
              if (!same(old.value,expected)) throw new Error("reuse mismatch: "+name);
              tel.count("compute.validated."+name,1);
            } catch (err) {
              remove(key,"invalidate");
              tel.count("compute.validation_failed."+name,1);
              throw err;
            }
          }
          counts.hit++;
          if (old.generation !== generation && entries.get(key) === old) {
            if (oldest === old) oldest = undefined;
            old.generation = generation;
            entries.delete(key);
            entries.set(key,old);
          }
          return old.value;
        }
        remove(key,"invalidate");
      }
      counts.miss++;
      const snapshot = deps.length ? deps.slice() : empty;
      const value = derive();
      if (value && typeof value.then === "function") throw new TypeError("async derivation");
      if (typeof weight === "function") weight = weight(value);
      if (!Number.isSafeInteger(weight) || weight < 0) throw new RangeError("invalid weight");
      // A recursive derivation may have populated the same key.
      remove(key,"invalidate");
      if (weight <= maxWeight) {
        while (entries.size >= maxEntries || total + weight > maxWeight) {
          const first = front();
          // A sequential scan larger than the budget would evict the very
          // next item on every pass. Keep a stable subset within a generation.
          if (generation > 0 && first.generation === generation) {
            counts.bypass++;
            return value;
          }
          remove(first.key,"evict");
        }
        entries.set(key,{key,deps:snapshot,value,weight,generation});
        total += weight;
      }
      return value;
    },
    flush() {
      cursor = oldest = undefined;
      for (const [event,n] of Object.entries(counts)) if (n) {
        tel.count("compute."+event+"."+name,n);
        counts[event] = 0;
      }
    }
  };
}
module.exports = {memo};
