export function replace() {
  const native = Array.from;
  try {
    Array.from = (() => [99]) as typeof Array.from;
    return Array.from([1])[0];
  } finally {
    Array.from = native;
  }
}

export function copy() {
  return Array.from([1])[0];
}
