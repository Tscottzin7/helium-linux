#!/usr/bin/env bash
set -euo pipefail

container() {
  docker run --rm --network none --cpus 2 --memory 12g \
    --user "$(id -u):$(id -g)" \
    --env HOME=/tmp --env DEPOT_TOOLS_UPDATE=0 --env GOMAXPROCS=2 \
    --env SCCACHE_DIR=/tmp/helium-sccache --env SCCACHE_CACHE_SIZE=1G \
    --env SISO_PATH=/repo/build/src/third_party/siso/cipd/siso \
    --mount "type=bind,source=$PWD,target=/repo" --workdir /repo/build/src \
    chromium-builder:trixie-slim "$@"
}

# CPU quota protects the runner. Affinity inside the container also bounds
# LLVM's --thinlto-jobs=all, which is already part of the upstream link command.
limited=(bash -ec '
  cpus=$(python3 -c "import os; print(\",\".join(map(str, sorted(os.sched_getaffinity(0))[:2])))")
  exec taskset -c "$cpus" "$@"
' --)
container "${limited[@]}" bash -euc '
  "$SISO_PATH" fs export -C out/Default | python3 /repo/scripts/motion-ci/restore-mtimes.py .
'
mkdir -p motion-dist
readelf -n build/src/out/Default/helium |
  awk "/Build ID:/ { print \$3 }" > motion-dist/upstream-build-id
test -s motion-dist/upstream-build-id

patch="$PWD/patches/helium/linux/helium-motion-pack.patch"
GIT_CEILING_DIRECTORIES="$PWD/build" git -C build/src apply --check "$patch"
GIT_CEILING_DIRECTORIES="$PWD/build" git -C build/src apply "$patch"
container "${limited[@]}" buildtools/linux64/gn gen out/Default --fail-on-unused-args
container "${limited[@]}" third_party/depot_tools/autoninja.py -C out/Default -j 2 -n chrome > motion-dist/plan.log 2>&1
steps=$(sed -nE 's/.*Build Succeeded: ([0-9]+) steps.*/\1/p' motion-dist/plan.log | tail -1)
if [[ ! "$steps" =~ ^[0-9]+$ ]] || (( steps == 0 || steps > 150 )); then
  tail -12 motion-dist/plan.log | cut -c1-180
  printf 'Expected an incremental plan with one to 150 steps.\n' >&2
  exit 1
fi
printf 'Incremental dry-run: %s steps\n' "$steps"
container "${limited[@]}" third_party/depot_tools/autoninja.py -C out/Default -j 2 chrome
