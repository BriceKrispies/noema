declare var probe: ((callback: (n: number) => number) => number) | null | undefined;
declare var bridge: {
  invoke?: (callback: (n: number) => number, version: number) => number;
  version: number;
};
