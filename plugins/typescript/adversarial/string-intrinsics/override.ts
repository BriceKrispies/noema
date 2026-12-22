export function sentinel() { return 1; }
export function read(s: string) { return s.toLowerCase(); }
export function patch() {
  const prototype = String.prototype;
  const saved = prototype.toLowerCase;
  try {
    prototype.toLowerCase = () => "override";
    return read("A");
  } finally {
    prototype.toLowerCase = saved;
  }
}
