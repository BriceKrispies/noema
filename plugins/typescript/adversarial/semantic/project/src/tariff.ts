export const freeUnits = 4;
export const unitRate = 3;

export function overage(units: number): number {
  const extra = units > freeUnits ? units - freeUnits : 0;
  return extra * unitRate;
}
