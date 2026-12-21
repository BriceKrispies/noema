// Unsupported replacements must fail explicitly. Ignoring one would return
// "original" while the compiler's emitted program returns "replacement".
class Replacement {
  read(): string { return "replacement"; }
}
function replaceClass(_v: any, _ctx: any): any {
  return Replacement;
}
export function unsupportedReplacement(): string {
  @replaceClass
  class Original {
    read(): string { return "original"; }
  }
  return new Original().read();
}
