// Modules created at runtime from a string: a Blob URL, imported, then revoked.

export async function importFromString<T = Record<string, unknown>>(source: string): Promise<T> {
  const url = URL.createObjectURL(new Blob([source], { type: "text/javascript" }));
  try {
    return (await import(url)) as T;
  } finally {
    URL.revokeObjectURL(url);
  }
}

// The second argument of Blob is a property bag, not a content type string.
// @ts-expect-error a bare string is not a BlobPropertyBag
export const legacyBlob = new Blob(["quarry"], "text/plain");
