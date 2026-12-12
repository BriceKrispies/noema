// A class that implements an interface the host declares (WG-6752): `implements` names a type only and is erased, so the
// class is the program's own class (and its base, when it extends one of the program's classes), not a host subclass.

class Failure {
  constructor(readonly code: number) {}
  describe(): string {
    return 'failure ' + this.code;
  }
}

class PlayError extends Failure implements MediaError {
  readonly MEDIA_ERR_ABORTED = 1 as const;
  readonly MEDIA_ERR_NETWORK = 2 as const;
  readonly MEDIA_ERR_DECODE = 3 as const;
  readonly MEDIA_ERR_SRC_NOT_SUPPORTED = 4 as const;
  constructor(code: number, readonly message: string) {
    super(code);
  }
  override describe(): string {
    return super.describe() + ': ' + this.message;
  }
}

export function play(code: number): string {
  const e = new PlayError(code, 'stalled');
  return e.describe() + ' / ' + (e.code === e.MEDIA_ERR_NETWORK ? 'network' : 'other');
}
