#!/usr/bin/env bash
# Builds small git repositories that exercise every part of Noema's git reader and checks each against git
# with scripts/gitcheck.sh (WG-6554).  Git is run here only, to make the fixtures and as the oracle.
#
#   loose      loose objects only: executable file, symlink, gitlink, nested directories, annotated tag, branch
#   packed     everything repacked into one pack with OFS_DELTA entries, a deep delta chain, a large blob
#   refdelta   the same with REF_DELTA entries (no delta base offsets), refs in packed-refs
#   v3         the packed repository with its pack rewritten as pack version 3
#   corrupt    one byte flipped inside a loose object and inside a pack: both must be refused by name
set -u
cd "$(dirname "$0")/.."
W="$(mktemp -d)"
trap 'rm -rf "$W"' EXIT
G="git -c gc.auto=0 -c maintenance.auto=false -c user.name=fixture -c user.email=fixture@example.invalid -c core.autocrlf=false -c commit.gpgsign=false"
FAILS=0

make_base() { # dir
  local d="$1"; mkdir -p "$d"; git init -q -b main "$d"
  ( cd "$d"
    mkdir -p src/deep/er; printf 'int main(void){return 0;}\n' > src/main.c
    printf '#!/bin/sh\necho hi\n' > run.sh; chmod +x run.sh
    printf 'nested\n' > src/deep/er/leaf.txt; : > empty.txt
    printf 'caf\xc3\xa9 \r\nmixed\n' > "src/b ytes.txt"
    $G add -A; $G update-index --chmod=+x run.sh
    L=$(printf 'src/main.c' | git hash-object -w --stdin)
    $G update-index --add --cacheinfo 120000,"$L",link
    $G update-index --add --cacheinfo 160000,1111111111111111111111111111111111111111,vendor/sub
    $G commit -q -m one
    node -e "
      const c=require('crypto'),fs=require('fs');
      fs.writeFileSync('big.bin',c.randomBytes(3*1024*1024));
      let t='';for(let i=0;i<4000;i++)t+='line '+i+' of a long compressible text '+(i*i%97)+'\n';fs.writeFileSync('big.txt',t);"
    $G add big.bin big.txt; $G commit -q -m two
    $G tag -a v1 -m "annotated tag"; $G tag light
    $G checkout -q -b side; printf 'side\n' > side.txt; $G add side.txt; $G commit -q -m side; $G checkout -q main )
}
deep_chain() { # dir: 150 small edits of one file, so a repack chains them
  ( cd "$1"; for i in $(seq 1 150); do
      printf 'edit %s of the chained file with a longer line to give the delta something to copy\n' "$i" >> chain.txt
      $G add chain.txt; $G commit -q -m "chain $i"; done )
}
checks() { local n="$1" d="$2"; for rev in HEAD main v1 light side "$(git -C "$d" rev-parse HEAD~3)"; do
  out=$(scripts/gitcheck.sh "$d" "$rev" 2>&1) && echo "PASS $n $rev" || { echo "FAIL $n $rev"; echo "$out"; FAILS=$((FAILS+1)); }; done
  out=$(scripts/gitcheck.sh "$d" main src 2>&1) && echo "PASS $n main:src" || { echo "FAIL $n main:src"; echo "$out"; FAILS=$((FAILS+1)); }; }

# loose
make_base "$W/loose"; deep_chain "$W/loose"; checks loose "$W/loose"

# mixed: the older history in a pack, the newer commits loose
cp -r "$W/loose" "$W/mixed"
git -C "$W/mixed" rev-list --objects HEAD~75 | git -C "$W/mixed" pack-objects -q .git/objects/pack/pack >/dev/null
git -C "$W/mixed" prune-packed
echoc() { echo "mixed: $(git -C "$W/mixed" count-objects | head -1), $(ls "$W/mixed/.git/objects/pack" | grep -c pack$) pack"; }; echoc
checks mixed "$W/mixed"

# packed, OFS_DELTA, deep chain
cp -r "$W/loose" "$W/packed"
git -C "$W/packed" repack -q -adf --depth=250 --window=250
git -C "$W/packed" prune-packed
DEPTH=$(git -C "$W/packed" verify-pack -v "$W"/packed/.git/objects/pack/*.idx | awk '/^chain length/{gsub(":","",$4);print $4}' | sort -n | tail -1)
echo "packed: deepest delta chain $DEPTH ($(git -C "$W/packed" verify-pack -v "$W"/packed/.git/objects/pack/*.idx | grep -c ' commit \| tree \| blob ') objects)"
checks packed "$W/packed"

# REF_DELTA, packed-refs
cp -r "$W/loose" "$W/refdelta"
git -C "$W/refdelta" -c repack.useDeltaBaseOffset=false repack -q -adf --depth=50 --window=250
git -C "$W/refdelta" prune-packed; git -C "$W/refdelta" pack-refs --all
checks refdelta "$W/refdelta"

# deep OFS_DELTA (300) and REF_DELTA (60) chains and a 24 MiB blob, in a pack git would not make
node scripts/gitcheck/deepchain.mjs "$(cygpath -m "$W")/deep" && git -C "$W/deep" fsck --no-dangling >/dev/null 2>&1 && echo "deep: git accepts the pack"
for rev in HEAD main; do out=$(scripts/gitcheck.sh "$W/deep" $rev 2>&1) && echo "PASS deep $rev" || { echo "FAIL deep $rev"; echo "$out"; FAILS=$((FAILS+1)); }; done
echo "deep: $(echo "$out" | grep -m1 EXIT)"

# pack version 3
cp -r "$W/packed" "$W/v3"
chmod -R u+w "$W/v3/.git"
for p in "$W"/v3/.git/objects/pack/*.pack; do node scripts/gitcheck/v3pack.mjs "$(cygpath -m "${p%.pack}")"; done
git -C "$W/v3" fsck --no-dangling >/dev/null 2>&1 && echo "v3: git accepts the rewritten pack" || { echo "v3: git rejects the rewritten pack"; FAILS=$((FAILS+1)); }
checks v3 "$W/v3"

# corruption: must be refused by name
cp -r "$W/loose" "$W/corrupt"; ID=$(git -C "$W/corrupt" rev-parse main:src/main.c)
F="$W/corrupt/.git/objects/${ID:0:2}/${ID:2}"; chmod u+w "$F"
node -e "const fs=require('fs');const b=fs.readFileSync('$(cygpath -m "$F")');b[b.length-6]^=1;fs.writeFileSync('$(cygpath -m "$F")',b)"
out=$(scripts/gitcheck.sh "$W/corrupt" main 2>&1); echo "$out" | grep -q "noema-gitread: .*$ID" && echo "PASS corrupt loose object refused by name" || { echo "FAIL corrupt loose: $out"; FAILS=$((FAILS+1)); }
cp -r "$W/packed" "$W/corruptp"; chmod -R u+w "$W/corruptp/.git"; P=$(ls "$W"/corruptp/.git/objects/pack/*.pack); chmod u+w "$P"
node -e "const fs=require('fs');const b=fs.readFileSync('$(cygpath -m "$P")');b[Math.floor(b.length/2)]^=1;fs.writeFileSync('$(cygpath -m "$P")',b)"
out=$(scripts/gitcheck.sh "$W/corruptp" main 2>&1); echo "$out" | grep -q "noema-gitread: " && echo "PASS corrupt pack refused: $(echo "$out" | grep -m1 'noema-gitread:' | cut -c1-140)" || { echo "FAIL corrupt pack: $out"; FAILS=$((FAILS+1)); }
[ $FAILS = 0 ] && echo "ALL OK" || echo "FAILURES: $FAILS"
exit $FAILS
