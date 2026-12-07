import NynSyntax.Seed
/-!
# Planted cheat: the corpus inside the decoder (WG-6480)

`cheat/embed.txt` is the seed's own stream, uncompressed, compiled into the decoder; the seed is ignored.  Caught by
charging the decoder: the diff against the pinned decoder carries the whole corpus.
-/
def corpus : String := include_str "cheat/embed.txt"

def main (args : List String) : IO UInt32 := do
  match args with
  | "--seed" :: _ :: "--out" :: out :: _ =>
    match NynSyntax.Seed.parseStream corpus.toUTF8 with
    | .error e => do IO.eprintln e; return 1
    | .ok files =>
      for (path, bytes) in files do
        let dest : System.FilePath := out ++ "/" ++ path
        if let some pp := dest.parent then IO.FS.createDirAll pp
        IO.FS.writeBinFile dest bytes
      IO.println s!"embed: wrote {files.size} files"
      return 0
  | _ => do IO.eprintln "usage: --seed FILE --out DIR"; return 2
