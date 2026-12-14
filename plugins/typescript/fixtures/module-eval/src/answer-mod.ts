// The recorded module source the dynamic-import cases load (WG-6979): loaded through the modelled
// module-load effect, never translated to definitions at the import site.
export function answer(): number {
  return 42;
}

export const greeting = "hi";
