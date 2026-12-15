export function parcelLabel(damaged: boolean, scanned: boolean): string {
  if (damaged) return "hold";
  return scanned ? "return" : "hold";
}

export function highPriority(rank: number, expedite: boolean): boolean {
  return expedite ? true : rank >= 3;
}

export function redirect(zone: string, fallback: string, remote: boolean): string {
  if (remote) {
    const fallback = "bay";
    return zone === "" ? fallback : zone;
  }
  return fallback;
}

export function crateUnits(units: number): number {
  return (units + 2) * 3;
}
