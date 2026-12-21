// With experimentalDecorators and emitDecoratorMetadata the emitted helper
// probes Reflect.metadata and may call it before applying the decorator.
// Running just the class decorator would lose that observation.
function keep(target: any): any { return target; }
export function metadataBoundary(): number {
  @keep
  class Explicit {
    constructor(public x: number) {}
  }
  return new Explicit(4).x;
}
