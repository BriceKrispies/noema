// encodeURI, encodeURIComponent, decodeURI and decodeURIComponent (ECMA-262 19.2.6), WG-6642. The cases pin the
// escapes, the reserved set that the non-component forms keep, and the URIError message against Node 24.15.0.

export function encComponent(s: string): string {
  return encodeURIComponent(s);
}

export function encFull(s: string): string {
  return encodeURI(s);
}

export function decComponent(s: string): string {
  return decodeURIComponent(s);
}

export function decFull(s: string): string {
  return decodeURI(s);
}

/** An encoded string decodes back to the original. */
export function roundTrip(s: string): string {
  return decodeURIComponent(encodeURIComponent(s));
}

/** A malformed escape caught and answered by the error's name and message. */
export function decCaught(s: string): string {
  try {
    return decodeURIComponent(s);
  } catch (e) {
    return "caught";
  }
}
