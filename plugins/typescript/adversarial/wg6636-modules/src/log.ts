// The bottom of a chain of modules (log <- a <- b <- main): an exported mutable object, an exported array and an exported
// `let` that the other modules read and change.

export const events: string[] = [];
export const shared = { hits: 0, label: "shared" };
export let stamp = 0;

export function note(name: string): void {
  stamp += 1;
  events.push(name + stamp);
}

export function undoNote(): void {
  events.pop();
  stamp -= 1;
}
