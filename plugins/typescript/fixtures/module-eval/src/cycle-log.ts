export const log: string[] = [];

export function note(s: string): void {
  log.push(s);
}

export function notes(): string {
  return log.join(",");
}
