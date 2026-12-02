#!/usr/bin/env bash
set -euo pipefail

: "${UPSTREAM_RUN_ID:?workflow input missing}"
[[ "$UPSTREAM_RUN_ID" =~ ^[0-9]+$ ]]
[[ ${GITHUB_ACTIONS:-} == true && ${RUNNER_ENVIRONMENT:-} == github-hosted ]]
[[ $(uname -m) == x86_64 ]]
repo=imputnet/helium-linux
base=2bbc49a7139847c9df810ce6c72573aef007e57d
api="https://api.github.com/repos/$repo/actions/runs/$UPSTREAM_RUN_ID"
curl_options=(--fail --silent --show-error --proto '=https' --proto-redir '=https'
              --connect-timeout 15 --max-time 120 --retry 3)
meta=$(curl "${curl_options[@]}" "$api/artifacts?per_page=100")
for name in build-cache-x86_64 docker-image-x86_64; do
  jq -e --arg name "$name" --arg base "$base" --arg run "$UPSTREAM_RUN_ID" '
    [.artifacts[] | select(.name == $name and .expired == false and
       .workflow_run.head_sha == $base and (.workflow_run.id|tostring) == $run and
       (.digest | type == "string" and test("^sha256:[0-9a-f]{64}$")))] | length == 1
  ' <<< "$meta" > /dev/null
done

# Use the upstream cleanup plus the preinstalled language tool cache on this
# ephemeral hosted runner. Check disk space before fetching the large seed.
bash .github/scripts/cleanup.sh
if [[ -d /opt/hostedtoolcache ]]; then
  sudo find /opt/hostedtoolcache -mindepth 1 -delete
fi
if ! command -v bsdtar >/dev/null; then
  sudo apt-get update -qq
  sudo apt-get install -y --no-install-recommends libarchive-tools
fi
available=$(df -B1 --output=avail . | tail -1)
printf 'Free bytes before restore: %s\n' "$available"
if (( available < 38 * 1024**3 )); then
  printf 'The standard runner has insufficient disk for the verified seed.\n' >&2
  exit 1
fi
df -h .
free -h

scratch=$(mktemp -d "$PWD/motion-download.XXXXXX")
download_member() {
  local name=$1 member=$2 row id expected fifo digest_pid result=0
  row=$(jq -r --arg name "$name" '.artifacts[] | select(.name == $name and .expired == false) | [.id,.digest] | @tsv' <<< "$meta")
  read -r id expected <<< "$row"
  [[ "$id" =~ ^[0-9]+$ && "$expected" =~ ^sha256:[0-9a-f]{64}$ ]]
  fifo="$scratch/digest.pipe"
  mkfifo "$fifo"
  sha256sum < "$fifo" > "$scratch/digest" &
  digest_pid=$!
  # nightly.link resolves an anonymous download from the public Actions run.
  # The digest is obtained separately from GitHub's API. No archive payload
  # is unpacked into the build tree before this comparison succeeds.
  curl --fail --silent --show-error --location --proto '=https' --proto-redir '=https' \
    --connect-timeout 15 --max-time 900 \
    "https://nightly.link/$repo/actions/artifacts/$id.zip" |
    tee --output-error=exit-nopipe "$fifo" | bsdtar -xOf - "$member" > "$scratch/$member" || result=$?
  wait "$digest_pid"
  unlink "$fifo"
  (( result == 0 ))
  [[ "sha256:$(cut -d " " -f 1 "$scratch/digest")" == "$expected" ]]
  printf 'Verified %s artifact %s\n' "$name" "$id"
}

download_member docker-image-x86_64 chromium-builder.tar
docker load -i "$scratch/chromium-builder.tar"
unlink "$scratch/chromium-builder.tar"
docker image inspect chromium-builder:trixie-slim --format '{{.Id}} {{.Architecture}}'

download_member build-cache-x86_64 build-cache-x86_64.tar.zst
test ! -e build
zstd -dc "$scratch/build-cache-x86_64.tar.zst" | tar -xpf - --no-same-owner
unlink "$scratch/build-cache-x86_64.tar.zst"
unlink "$scratch/digest"
rmdir "$scratch"
test -x build/src/out/Default/helium
test -f build/src/out/Default/.siso_fs_state
available=$(df -B1 --output=avail . | tail -1)
if (( available < 9 * 1024**3 )); then
  printf 'The restored tree leaves insufficient disk for the linker.\n' >&2
  exit 1
fi
df -h .
