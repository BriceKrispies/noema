// A throw must reach the nearest handler before the next operation.
export function literal() {
  try { return 1n / 0n; } catch { return 42n; }
}

export function dynamic(d: bigint) {
  try { return 7n / d; } catch { return 42n; }
}

export function uncaught(d: bigint) {
  return 1n / d;
}

// These annotations are erased at runtime. The caller can pass BigInts.
export function hidden(x: number, y: number) {
  try { return x / y === 0; }
  catch (e) { return e instanceof RangeError; }
}

export function mixed(x: number, y: number) {
  try { return x / y === 0; }
  catch (e) { return e instanceof TypeError; }
}

export function assign(d: bigint) {
  let v = 7n;
  try { v /= d; }
  catch { return v; }
  return v;
}

export function compound() {
  let v = 11n;
  let d = 1n;
  try { v %= (d = 0n); }
  catch { return v + d; }
  return -1n;
}

export function rethrow(d: bigint) {
  try { return 1n / d === 1n; }
  catch (first) {
    const saved = first;
    try { throw first; }
    catch (second) {
      return saved === second && second instanceof RangeError &&
        second instanceof Error && second.message === "Division by zero";
    }
  }
}

export function distinct(d: bigint) {
  try { return 1n / d === 1n; }
  catch (first) {
    try { return 2n % d === 1n; }
    catch (second) { return first !== second; }
  }
}

// The RHS effect survives, the assignment and its successor do not run.
// Finally runs after the catch and can observe the updated state.
export function effects() {
  let v = 10n;
  let d = 1n;
  try { v /= (d = 0n); v = 99n; }
  catch { v += d + 1n; }
  finally { v += 1n; }
  return v;
}
