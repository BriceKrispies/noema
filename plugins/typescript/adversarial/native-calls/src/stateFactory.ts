let current = 1;
export function change(n: number) { current = n; return 3; }
function make() { return (arg: number) => current * 10 + arg; }
export const invoke = make();
