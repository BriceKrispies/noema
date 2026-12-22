// A shared prefix must never imply SameValueZero. Deleted entries remain holes.
export function keyLookup() {
  const set = new Set<unknown>();
  set.add("abcd");
  set.add("abcde");
  set.add("abcdX");
  set.add(42);
  set.delete("abcd");
  return !set.has("abcd") && !set.has("abcdY") && set.has("abcdX") &&
    set.has(42) && set.has("abcde") && set.size === 3;
}

export function mapKeyLookup() {
  const m = new Map<string, number>();
  m.set("abcdefghij\u0000", 1);
  m.set("abcdefghij\u0001", 2);
  m.set("abcdefghij\u0000", 3);
  m.set("", 4);
  return m.get("abcdefghij\u0000") === 3 && m.get("abcdefghij\u0001") === 2 &&
    m.get("abcdefghij") === undefined && m.get("") === 4 && m.size === 3;
}
