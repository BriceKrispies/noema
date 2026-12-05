#!/usr/bin/env bash
# The pinned image of the container tier (WG-6277): pull it by digest, or check that it is present.
#
#   scripts/toolchain-image.sh          check: the image is present under the pinned digest
#   scripts/toolchain-image.sh pull     pull it by digest (the only step that uses the network), then check
#
# The image is mstorsjo/llvm-mingw (clang 23 for the x86_64-w64-mingw32 target, MinGW-w64 headers and
# libraries), pinned by the manifest-list digest below.  The tool objects name the same digest.
# Tool runs never pull: the engine is started with --pull=never.
set -eu

IMAGE="docker.io/mstorsjo/llvm-mingw"
DIGEST="069f854f06ad67c965ae0760a3f183787572bf8c4e177d33ca413bbf36779475"
REF="$IMAGE@sha256:$DIGEST"
ENGINE="${NOEMA_PODMAN:-podman}"

if [ "${1:-check}" = "pull" ]; then
  "$ENGINE" pull "$REF"
fi

repo_digests=$("$ENGINE" image inspect --format '{{json .RepoDigests}}' "$REF" 2>/dev/null || true)
case "$repo_digests" in
  *"$REF"*) ;;
  *) echo "image $REF is not present under its digest; run: scripts/toolchain-image.sh pull" >&2; exit 1 ;;
esac
echo "present: $REF"
