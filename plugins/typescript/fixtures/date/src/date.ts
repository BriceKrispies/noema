// Fixture of the Date model (WG-6651): each export returns a number or a string, so the agreement compares Node's answer
// (run under TZ=UTC) with the translation. Refused forms (a non-ISO text, the host clock) are not in this file.

export function utcMs(y: number, m: number, d: number, h: number, mi: number, s: number, ms: number): number {
  return new Date(y, m, d, h, mi, s, ms).getTime();
}

export function utcMsMonth(y: number, m: number): number {
  return new Date(y, m).getTime();
}

export function utcOf(y: number, m: number, d: number): number {
  return Date.UTC(y, m, d);
}

export function isoOf(t: number): string {
  return new Date(t).toISOString();
}

export function isoOfParts(y: number, m: number, d: number, h: number, mi: number): string {
  return new Date(y, m, d, h, mi).toISOString();
}

export function yearOf(t: number): number {
  return new Date(t).getFullYear();
}

export function monthOf(t: number): number {
  return new Date(t).getMonth();
}

export function dateOf(t: number): number {
  return new Date(t).getDate();
}

export function dayOf(t: number): number {
  return new Date(t).getDay();
}

export function hoursOf(t: number): number {
  return new Date(t).getHours();
}

export function minutesOf(t: number): number {
  return new Date(t).getMinutes();
}

export function secondsOf(t: number): number {
  return new Date(t).getSeconds();
}

export function msOf(t: number): number {
  return new Date(t).getMilliseconds();
}

export function setHoursOf(t: number, h: number): number {
  return new Date(t).setHours(h);
}

export function setFullYearOf(t: number, y: number): number {
  return new Date(t).setFullYear(y);
}

export function setMonthOf(t: number, m: number, d: number): number {
  return new Date(t).setMonth(m, d);
}

export function setMsOf(t: number, ms: number): number {
  return new Date(t).setMilliseconds(ms);
}

export function parseIso(s: string): number {
  return Date.parse(s);
}

export function fromText(s: string): number {
  return new Date(s).getTime();
}

export function clipOf(t: number): number {
  return new Date(t).getTime();
}

export function stringOf(t: number): string {
  return new Date(t).toString();
}

export function utcStringOf(t: number): string {
  return new Date(t).toUTCString();
}
