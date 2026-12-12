// A static field whose initialiser makes a host request (WG-6732): it runs in its module's evaluation, where the host
// answers, not when the starting heap is built, which has no host. Without a case: the translated program must type.
declare function hostToken(name: string): number;

export class Tokens {
  static SAMPLE = hostToken("sample");
  static PLAIN = 3;
}

export function sampleToken(): number {
  return Tokens.SAMPLE + Tokens.PLAIN;
}
