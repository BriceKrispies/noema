"use strict";
// One owner per immutable request or checker. Keys locate candidates. The full
// dependency tuple must match before reuse. Only synchronous derivations belong
// here. Never memoize authorization, input validation or publication.
function memo(tel, name, {maxEntries, maxWeight = Infinity, maxVariants = 1, enabled = true, validate = false,
    same = Object.is} = {}) {
  if (!Number.isSafeInteger(maxEntries) || maxEntries < 1 || !(maxWeight > 0) ||
      !Number.isSafeInteger(maxVariants) || maxVariants < 1)
    throw new RangeError("invalid computation bounds");
  const entries = new Map();
  // A key can have several exact dependency tuples, e.g. two consumers
  // alternating between different parser settings. All variants compete
  // for the same generation, entry and weight budgets. The secondary
  // index owns no keys beyond the lifetime of the corresponding entries.
  const variants = maxVariants > 1 ? new Map() : null;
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
  const counts = {hit:0, miss:0, invalidate:0, evict:0, bypass:0, alternate:0};
  function remove(old, reason) {
    if (!old || !entries.delete(variants ? old : old.key)) return;
    if (oldest === old) oldest = undefined;
    if (variants) {
      const bucket = variants.get(old.key);
      bucket.delete(old);
      if (!bucket.size) variants.delete(old.key);
    }
    total -= old.weight;
    counts[reason]++;
  }
  function invalidate(key) {
    if (!variants) return remove(entries.get(key),"invalidate");
    const bucket = variants.get(key);
    if (bucket) for (const old of bucket) remove(old,"invalidate");
  }
  function candidate(key,deps) {
    if (!variants) return entries.get(key);
    const bucket = variants.get(key);
    if (bucket) for (const old of bucket) if (matches(old,key,deps)) return old;
  }
  return {
    get size() { return entries.size; },
    invalidate,
    expire(before) {
      // The caller supplies a monotonically increasing generation.
      for (const v of entries.values()) {
        if (v.generation > before) break;
        remove(v,"evict");
      }
    },
    get(key, deps, derive, weight = 1, generation = 0) {
      if (!enabled) return derive();
      const old = candidate(key,deps);
      if (old) {
        if (variants || matches(old,key,deps)) {
          if (validate) {
            try {
              const expected = tel.span("compute.reference."+name,derive);
              if (expected && typeof expected.then === "function") throw new TypeError("async derivation");
              if (!same(old.value,expected)) throw new Error("reuse mismatch: "+name);
              tel.count("compute.validated."+name,1);
            } catch (err) {
              invalidate(key);
              tel.count("compute.validation_failed."+name,1);
              throw err;
            }
          }
          counts.hit++;
          const slot = variants ? old : key;
          if (old.generation !== generation && entries.get(slot) === old) {
            if (oldest === old) oldest = undefined;
            old.generation = generation;
            entries.delete(slot);
            entries.set(slot,old);
            if (variants) {
              const bucket = variants.get(key);
              if (bucket.size > 1 && bucket.values().next().value === old) counts.alternate++;
              bucket.delete(old);
              bucket.add(old);
            }
          }
          return old.value;
        }
        remove(old,"invalidate");
      }
      counts.miss++;
      const snapshot = deps.length ? deps.slice() : empty;
      const value = derive();
      if (value && typeof value.then === "function") throw new TypeError("async derivation");
      if (typeof weight === "function") weight = weight(value);
      if (!Number.isSafeInteger(weight) || weight < 0) throw new RangeError("invalid weight");
      // A recursive derivation may have populated the same key.
      remove(candidate(key,snapshot),"invalidate");
      if (weight <= maxWeight) {
        const bucket = variants?.get(key);
        if (bucket && bucket.size >= maxVariants) remove(bucket.values().next().value,"evict");
        while (entries.size >= maxEntries || total + weight > maxWeight) {
          const first = front();
          // A sequential scan larger than the budget would evict the very
          // next item on every pass. Keep a stable subset within a generation.
          if (generation > 0 && first.generation === generation) {
            counts.bypass++;
            return value;
          }
          remove(first,"evict");
        }
        const entry = {key,deps:snapshot,value,weight,generation};
        if (variants) {
          if (!variants.has(key)) variants.set(key,new Set());
          variants.get(key).add(entry);
        }
        entries.set(variants ? entry : key,entry);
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
