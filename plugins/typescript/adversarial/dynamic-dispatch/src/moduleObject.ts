type T = {n?: number};
const OBJECT = <T>{};
const SIMPLE = {};
function read() { return OBJECT; }
function other() { return SIMPLE; }
export function sameObject() { return OBJECT === read(); }
export function aliasObject() {
  const alias = read();
  alias.n = 81;
  return read().n === 81;
}
export function sameSimple() { return SIMPLE === other(); }
export function aliasSimple() {
  const alias: T = other();
  alias.n = 82;
  return (other() as T).n === 82;
}
