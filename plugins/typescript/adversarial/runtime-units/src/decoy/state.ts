// Same basename and export shape, different module identity.
export let count = 40;

export function bump(): void {
  count += 10;
}
