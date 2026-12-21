// The function is hoisted. The class binding is still uninitialized at the call.
export const captured = readEarlyClass();
class Later { n = 3; }
export function readEarlyClass(): number {
  try { return new (Later as typeof Later)().n; } catch { return 9; }
}
