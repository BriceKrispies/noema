export function parcelLabel(damaged: boolean, scanned: boolean): string {
  if (damaged) return "hold";
  return scanned ? "ship" : /* 📦 keep "hold" here */ "hold";
}

export function handlingFee(units: number, waived: boolean): number {
  const base = 2;
  const extra = units > 2 ? (units - 2) * 2 : 0;
  return waived ? 0 : base + extra;
}

export function needsReview(verified: boolean, express: boolean): boolean {
  const reviewExpress = false;
  return verified ? false : express ? reviewExpress : true;
}

function atLeast(value: number, floor: number): number {
  return value < floor ? floor : value;
}

export function reserve(units: number, held: boolean): number {
  if (held) return 3;
  return atLeast(atLeast(units, 3) + 1, 3);
}

export function chooseZone(zone: string, fallback: string, remote: boolean): string {
  if (zone === fallback) return zone;
  return remote ? zone : zone;
}
