// Clean binding-pattern declarations (WG-6978 review): a rename element (`{ renA: boundA }`), a
// shorthand element without a default (`{ shClean }`) and a nested-pattern rename must stay clean —
// declarations-only, accounted as host-boundary declaration entries. Their counterparts with defaults
// are the negative shapes in `ambient-dts-bad` (`binding-ident-default.d.ts`,
// `binding-rename-default.d.ts`, `destructure-default.d.ts`).

export declare const { renA: boundA }: { renA: number };
export declare const { shClean }: { shClean: number };
export declare const { nestedClean: { innerClean } }: { nestedClean: { innerClean: number } };
