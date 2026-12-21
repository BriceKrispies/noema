import Noema.Lib.Stdlib.UnicodeNfIndex
/-! Writes `Noema/Lib/Stdlib/UnicodeNfData.lean`, the normalization index derived from the generated tables
(`Noema.Stdlib.UnicodeNfIndex.moduleText`). Run from the repository root after `lake build Noema.Lib.Stdlib.UnicodeNfIndex`:

    lake env lean --run tools/unicode-normalization/gen_nf_index.lean

Two runs give byte-identical output (the derivation is a pure function of `Noema.Stdlib.UnicodeTables`). -/

def main : IO Unit :=
  IO.FS.writeFile "Noema/Lib/Stdlib/UnicodeNfData.lean" Noema.Stdlib.UnicodeNfIndex.moduleText
