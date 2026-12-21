let count = 1n as unknown as number;

export function failedWrite(): number {
  try {
    count -= 1;
    return 0;
  } catch {
    return typeof count === "bigint" ? 1 : 2;
  }
}
