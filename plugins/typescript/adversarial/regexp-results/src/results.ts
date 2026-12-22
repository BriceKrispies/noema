export function punctuation(s: string) {
  return !s.match(/[.,;!?\n]$/);
}

export function group(s: string) {
  const hit = s.match(/(?:kind )(\w+)(?:\s|\{|<)/);
  if (hit === null || hit.length !== 2) return "none";
  return hit[1];
}

export function details(s: string) {
  const hit = /(A)(B)?()/.exec(s);
  return hit !== null && hit[0] === "A" && hit[1] === "A" && hit[2] === undefined &&
    hit[3] === "" && hit.length === 4 && hit.index === 2 && hit.input === s &&
    hit.groups === undefined && "groups" in hit && "2" in hit;
}

export function enumeration(s: string) {
  const hit = s.match(/(a)?b/);
  return hit ? Object.keys(hit).join(",") : "miss";
}

export function resetGroup(s: string) {
  const hit = /(?:(a)|(b))+/.exec(s);
  return hit !== null && hit[0] === "ab" && hit[1] === undefined && hit[2] === "b";
}

export function repeated(s: string) {
  const a = /a/g.exec(s);
  const b = /a/g.exec(s);
  if (!a || !b || a === b) return false;
  a[0] = "x";
  return b[0] === "a" && a[0] === "x" && a.index === b.index;
}

export function anchored(s: string) {
  const hit = /a/y.exec(s);
  return hit ? hit.index : -1;
}

export function empty(s: string) {
  const hit = s.match(/(?=(b))/);
  return hit !== null && hit.index === 1 && hit[0] === "" && hit[1] === "b";
}

export function split(s: string) {
  const xs = s.split(/(,)|(:)/);
  return xs.length === 7 && xs[1] === "," && xs[2] === undefined &&
    xs[3] === "y" && xs[4] === undefined && xs[5] === ":" && xs[6] === "z";
}

export function splitEmpty(s: string) {
  return s.split(/()/).join(":");
}

function checked(s: string) {
  if (!s) throw "empty";
  return s;
}

export function abrupt(s: string) {
  try {
    const m = /(x)/.exec(checked(s));
    return m === null ? "miss" : m[1];
  } catch {
    return "caught";
  }
}

// A mutable matcher is not a fresh literal at the point of execution.
export function escapes(s: string) {
  const re = /a/g;
  re.lastIndex = 1;
  return re.exec(s);
}
export function escapedState() {
  const hit = escapes("aa");
  return hit !== null && hit.index === 1 && hit.input === "aa" && hit[0] === "a" && escapes("a") === null;
}
export function named(s: string) {
  return /(?<word>a)/.exec(s);
}
export function insensitive(s: string) {
  return /a/i.exec(s);
}
export function impostor() {
  const obj = {match() {return "other";}};
  return (obj as unknown as string).match(/a/);
}
