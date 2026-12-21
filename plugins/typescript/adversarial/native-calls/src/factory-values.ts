export const counter = (seed: number) => (step: number) => {
  seed += step;
  return seed;
};

export let active = (n: number) => n;
export default active;

export function choose(offset: number): number {
  active = (n: number) => offset + n;
  return 3;
}

export const recording = (write: (s: string) => void) => (tag: string) => {
  write(tag);
  return (_value: any, _context: any): void => { write("+" + tag); };
};
