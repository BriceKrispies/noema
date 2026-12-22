export function lower(s: string) { return s.toLowerCase(); }
export function upper(s: string) { return s.toUpperCase(); }
export function unit(s: string, i: number) { return s.charAt(i); }
export function relative(s: string, i: number) { return s.at(i); }
export function last(s: string, p: string, i: number) { return s.lastIndexOf(p, i); }
export function tail(s: string, p: string) { return s.lastIndexOf(p); }
export function nested(s: string) { return s.toUpperCase().toLowerCase(); }

function checked(s: string) {
  if (s === "") throw "empty";
  return s;
}
export function abrupt(s: string) {
  try {
    return checked(s).toLowerCase();
  } catch {
    return "caught";
  }
}

export function ordered(s: string) {
  let i = 0;
  return s.at(i++) + ":" + i;
}

export function shadow(s: string) {
  const String = "local";
  return String + s.toLowerCase();
}

// A cast must never turn an own method into the default intrinsic.
export function impostor() {
  const fake = {toLowerCase() { return "own"; }};
  return (fake as unknown as string).toLowerCase();
}
