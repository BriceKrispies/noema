"use strict";
// One owner per immutable request or checker. Keys locate candidates. The full
// dependency tuple must match before reuse. Only synchronous derivations belong
// here. Never memoize authorization, input validation or publication.
function memo(tel, name, {maxEntries, maxWeight = Infinity, enabled = true} = {}) {
  if (!Number.isSafeInteger(maxEntries) || maxEntries < 1 || !(maxWeight > 0))
    throw new RangeError("invalid computation bounds");
  const entries = new Map();
  let total = 0;
  const counts = {hit:0, miss:0, invalidate:0, evict:0};
  function remove(key, reason) {
    const old = entries.get(key);
    if (old) {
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
        if (old.deps.length === deps.length && old.deps.every((v,i)=>Object.is(v,deps[i]))) {
          counts.hit++;
          old.generation = generation;
          entries.delete(key);
          entries.set(key,old);
          return old.value;
        }
        remove(key,"invalidate");
      }
      counts.miss++;
      const snapshot = deps.slice();
      const value = derive();
      if (value && typeof value.then === "function") throw new TypeError("async derivation");
      if (typeof weight === "function") weight = weight(value);
      if (!Number.isSafeInteger(weight) || weight < 0) throw new RangeError("invalid weight");
      if (weight <= maxWeight) {
        while (entries.size >= maxEntries || total + weight > maxWeight)
          remove(entries.keys().next().value,"evict");
        entries.set(key,{deps:snapshot,value,weight,generation});
        total += weight;
      }
      return value;
    },
    flush() {
      for (const [event,n] of Object.entries(counts)) if (n) {
        tel.count("compute."+event+"."+name,n);
        counts[event] = 0;
      }
    }
  };
}
module.exports = {memo};
