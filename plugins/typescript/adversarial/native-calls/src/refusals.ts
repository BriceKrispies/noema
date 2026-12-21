// This switch owns a lexical declaration. Until the translator supports
// that scope, a direct call must inherit the refusal, including through a
// cycle. Other targets of the same dynamic dispatcher must remain callable.
class Mixed {
  static unsupported(n: number): number {
    switch (n) {
      case 0:
        const local = 41;
        return local;
      default:
        return 17;
    }
  }

  static left(n: number): number {
    return n === 0 ? Mixed.unsupported(n) : Mixed.right(n - 1);
  }

  static right(n: number): number {
    return Mixed.left(n);
  }

  blocked(): number {
    return Mixed.right(2);
  }

  allowed(): number {
    return 23;
  }
}

export function refusedDirect(): number {
  return Mixed.left(1);
}

export function refusedDynamic(): number {
  return new Mixed().blocked();
}

export function allowedDynamic(): number {
  return new Mixed().allowed();
}
