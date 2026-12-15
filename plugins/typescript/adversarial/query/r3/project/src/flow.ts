export function describe(serial: string | number): string {
  if (typeof serial === "string") {
    const chosen = serial;
    return "id:" + chosen;
  }
  return "other";
}

export function counter(start: number) {
  let total = start;
  return (amount: number) => {
    total += amount;
    return total;
  };
}
