"use strict";
function prefixMatches(snapshot, deps) {
  if (snapshot.length < deps.length) return false;
  for (let i=0;i<deps.length;i++) {
    if (Object.hasOwn(snapshot,i) !== Object.hasOwn(deps,i) ||
        !Object.is(snapshot[i],deps[i])) return false;
  }
  return true;
}

// A workspace can scan more inputs than it can retain. Prefer work that is
// costly to repeat relative to its retained size, within the active context.
// The focus is only an eviction hint. It never authorizes a cache hit.
function retention() {
  const tiers = new Map();
  let focus = [];
  function add(entry) {
    const rank = prefixMatches(entry.deps,focus) ? entry.priority : -Infinity;
    let tier = tiers.get(rank);
    if (!tier) tiers.set(rank,tier={rank,weight:0,items:new Set()});
    tier.items.add(entry);
    tier.weight += entry.weight;
    entry.tier = tier;
  }
  return {
    focus(deps, entries) {
      focus = deps.slice();
      tiers.clear();
      for (const entry of entries) add(entry);
    },
    add,
    remove(entry) {
      const tier = entry.tier;
      tier.items.delete(entry);
      tier.weight -= entry.weight;
      if (!tier.items.size) tiers.delete(tier.rank);
    },
    admit(entry, excess, full, replaced, evict) {
      if (replaced) excess -= replaced.weight;
      if (excess <= 0 && (!full || replaced)) {
        if (replaced) evict(replaced,"evict");
        return true;
      }
      const rank = prefixMatches(entry.deps,focus) ? entry.priority : -Infinity;
      const eligible = [];
      let available = 0;
      for (const tier of tiers.values()) if (tier.rank < rank) {
        eligible.push(tier);
        available += tier.weight - (tier === replaced?.tier ? replaced.weight : 0);
      }
      // Do not evict a useful subset to make room for a candidate that
      // still won't fit. Equal scores preserve the previous scan's winners.
      if (!eligible.length || available < excess) return false;
      if (replaced) evict(replaced,"evict");
      for (const tier of eligible.sort((a,b)=>a.rank-b.rank)) {
        for (const old of tier.items) {
          evict(old,"evict");
          excess -= old.weight;
          if (excess <= 0) return true;
        }
      }
      throw new Error("inconsistent retention weight");
    }
  };
}

// One owner per immutable request or checker. Keys locate candidates. The full
// dependency tuple must match before reuse. Only synchronous derivations belong
// here. Never memoize authorization, input validation or publication.
function scalar(value) {
  return value === null || (typeof value !== "object" && typeof value !== "function");
}

// Only closed, built-in operations on scalar inputs may skip replay. Neither
// a name, an option nor a comparator supplied by a caller confers that right.
function memo(tel,name,options) {
  return table(tel,name,options,true);
}

function table(tel, name, {maxEntries, maxWeight = Infinity, maxVariants = 1, enabled = true, validate = false,
    same = Object.is, priority, reusable} = {}, replay = true) {
  if (!Number.isSafeInteger(maxEntries) || maxEntries < 1 || !(maxWeight > 0) ||
      !Number.isSafeInteger(maxVariants) || maxVariants < 1)
    throw new RangeError("invalid computation bounds");
  const entries = new Map();
  const retained = priority && retention();
  // A key can have several exact dependency tuples, e.g. two consumers
  // alternating between different parser settings. All variants compete
  // for the same generation, entry and weight budgets. The secondary
  // index owns no keys beyond the lifetime of the corresponding entries.
  const variants = maxVariants > 1 ? new Map() : null;
  function matches(old,key,deps) {
    return Object.is(key,old.key) && old.deps.length === deps.length && prefixMatches(old.deps,deps);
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
  const counts = {hit:0, miss:0, invalidate:0, evict:0, bypass:0, alternate:0, distinct:0, mutated:0};
  function remove(old, reason) {
    if (!old || !entries.delete(variants ? old : old.key)) return;
    if (oldest === old) oldest = undefined;
    if (retained) retained.remove(old);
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
    get weight() { return total; },
    focus(deps) { if (retained) retained.focus(deps,entries.values()); },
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
      // A reference is not a snapshot, even if Object.freeze was called
      // on its root. Never retain compiler objects, buffers or their aliases.
      if (!scalar(key) || !Array.isArray(deps) || deps.some(x=>!scalar(x))) {
        counts.bypass++;
        const answer = derive();
        if (answer && typeof answer.then === "function") throw new TypeError("async derivation");
        return answer;
      }
      const old = candidate(key,deps);
      if (old) {
        const slot = variants ? old : key;
        let valid = !!variants || matches(old,key,deps);
        if (valid && reusable) {
          try {
            valid = reusable(old.value,key,deps);
            if (typeof valid !== "boolean") throw new TypeError("expected synchronous reuse predicate");
            valid = valid && entries.get(slot) === old;
          }
          catch (err) { invalidate(key); throw err; }
          if (!valid) counts.mutated++;
        }
        if (valid) {
          if (replay || validate) {
            try {
              const expected = tel.span("compute.reference."+name,derive);
              if (expected && typeof expected.then === "function") throw new TypeError("async derivation");
              const equal = same(old.value,expected);
              if (equal !== true || !Object.is(old.value,expected))
                throw new Error("reuse mismatch: "+name);
              tel.count("compute.validated."+name,1);
            } catch (err) {
              invalidate(key);
              tel.count("compute.validation_failed."+name,1);
              throw err;
            }
          }
          counts.hit++;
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
        if (entries.get(slot) === old) remove(old,"invalidate");
      } else if (variants?.has(key)) {
        counts.distinct++;
      }
      counts.miss++;
      const snapshot = deps.length ? deps.slice() : empty;
      const value = derive();
      if (value && typeof value.then === "function") throw new TypeError("async derivation");
      if (!scalar(value)) { counts.bypass++; return value; }
      if (typeof weight === "function") weight = weight(value);
      if (!Number.isSafeInteger(weight) || weight < 0) throw new RangeError("invalid weight");
      // Finish every user callback before taking any occupancy snapshot.
      // Like derive, a weight or priority function can reenter this cache.
      const rank = retained && weight <= maxWeight ? priority(value,weight) : 0;
      if (!Number.isFinite(rank)) throw new RangeError("invalid retention priority");
      remove(candidate(key,snapshot),"invalidate");
      if (weight <= maxWeight) {
        const bucket = variants?.get(key);
        const replaced = bucket && bucket.size >= maxVariants ? bucket.values().next().value : undefined;
        const entry = {key,deps:snapshot,value,weight,generation,priority:rank};
        if (retained) {
          if (!retained.admit(entry,total+weight-maxWeight,entries.size>=maxEntries,replaced,remove)) {
            counts.bypass++;
            return value;
          }
          retained.add(entry);
        } else if (replaced) remove(replaced,"evict");
        while (!retained && (entries.size >= maxEntries || total + weight > maxWeight)) {
          const first = front();
          // A sequential scan larger than the budget would evict the very
          // next item on every pass. Keep a stable subset within a generation.
          if (generation > 0 && first.generation === generation) {
            counts.bypass++;
            return value;
          }
          remove(first,"evict");
        }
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
const hex = Array.from({length:256},(_,i)=>i.toString(16).padStart(2,"0"));
function encode(s) {
  // Preserve individual code units, including unpaired surrogates.
  if (s.length > 128) return Buffer.from(s,"utf16le").swap16().toString("hex");
  let r = "";
  for (let i=0; i<s.length; i++) {
    const c = s.charCodeAt(i);
    r += hex[c >>> 8] + hex[c & 255];
  }
  return r;
}

function utf16(tel,{enabled=true,validate=false}={}) {
  const cache=table(tel,"utf16",{enabled,validate,maxEntries:16384,maxWeight:4*1024*1024},false);
  const empty=Object.freeze([]);
  return {
    encode(text) {
      if (typeof text !== "string") throw new TypeError("expected a string");
      return cache.get(text,empty,()=>encode(text),text.length*4);
    },
    flush:cache.flush
  };
}
module.exports = {memo,utf16,encode};
