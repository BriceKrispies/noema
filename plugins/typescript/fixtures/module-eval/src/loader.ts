// Dynamic import (WG-6979): a host module-load effect whose input is the evaluated specifier, recorded at
// the boundary. The loaded module's source is the recorded input; its exports are host handles.
export async function literalAnswer(): Promise<number> {
  return (await import("./answer-mod.js")).answer();
}

export async function computedAnswer(spec: string): Promise<number> {
  return (await import(spec)).answer();
}

// A two-argument dynamic import is refused by name (`js.refused.call-arity`): the modelled load effect
// carries exactly the specifier (WG-6979 resubmission, fixture (d); see expected.txt).
export async function badArity(): Promise<number> {
  // @ts-expect-error a second import argument needs a newer module setting; the translation refuses it by name
  return (await import("./answer-mod.js", {})).answer();
}

export async function blobAnswer(source: string): Promise<number> {
  const url = URL.createObjectURL(new Blob([source], { type: "text/javascript" }));
  try {
    return (await import(url)).answer();
  } finally {
    URL.revokeObjectURL(url);
  }
}
