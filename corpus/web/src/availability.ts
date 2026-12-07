// Day grid for the availability view: every 15-minute slot start from 08:00 to 21:45 UTC.

export interface SlotCell {
  slot: string;
  free: boolean;
}

export function allSlots(): string[] {
  const out: string[] = [];
  for (let minute = 8 * 60; minute <= 21 * 60 + 45; minute += 15) {
    const hh = String(Math.floor(minute / 60)).padStart(2, "0");
    const mm = String(minute % 60).padStart(2, "0");
    out.push(`${hh}:${mm}`);
  }
  return out;
}

export function slotGrid(freeSlots: readonly string[]): SlotCell[] {
  const free = new Set(freeSlots);
  return allSlots().map((slot) => ({ slot, free: free.has(slot) }));
}

export function utcDay(date: Date = new Date()): string {
  return date.toISOString().slice(0, 10);
}
