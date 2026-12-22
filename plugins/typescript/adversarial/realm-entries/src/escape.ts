declare function receive(x: unknown): void;
export function publish() { receive(Object); }
export function own() { return Object.hasOwn({x: 1}, 'x'); }
