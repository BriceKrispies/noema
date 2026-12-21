export let count = 1;
export /* fixed at evaluation */ default count;

export function bump(): number {
  return ++count;
}
