// Display helpers grouped in a namespace.

export namespace Format {
  export function cents(value: number | bigint): string {
    const n = Number(value);
    const sign = n < 0 ? "-" : "";
    const abs = Math.abs(n);
    return `${sign}$${Math.floor(abs / 100)}.${String(abs % 100).padStart(2, "0")}`;
  }

  export function minutesBetween(startIso: string, endIso: string): number {
    return Math.ceil((Date.parse(endIso) - Date.parse(startIso)) / 60000);
  }

  /** A datetime-local value (local time) as the server's exact YYYY-MM-DDTHH:MM:SSZ (UTC). */
  export function serverTime(local: string): string {
    const when = new Date(local);
    if (Number.isNaN(when.getTime())) {
      return local;
    }
    return when.toISOString().replace(/\.\d{3}Z$/, "Z");
  }
}
