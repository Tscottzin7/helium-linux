#!/usr/bin/env bash
set -euo pipefail
out=build/src/out/Default
name=helium-motion-pack-linux-x86_64
stage="motion-dist/$name"
mkdir -p "$stage"
build_id=$(readelf -n "$out/helium" | awk '/Build ID:/ { print $3 }')
[[ -n "$build_id" && "$build_id" != "$(cat motion-dist/upstream-build-id)" ]]
for file in helium helium_crashpad_handler chrome_100_percent.pak chrome_200_percent.pak \
    hyphen-data icudtl.dat locales libEGL.so libGLESv2.so libqt5_shim.so libqt6_shim.so \
    libvk_swiftshader.so libvulkan.so.1 product_logo_256.png resources.pak \
    v8_context_snapshot.bin vk_swiftshader_icd.json; do
  cp -r "$out/$file" "$stage/"
done
install -m 755 package/helium-wrapper.sh "$stage/helium-wrapper"
install -m 755 scripts/motion-ci/launcher.sh "$stage/helium-motion-v1"
install -m 644 LICENSE "$stage/LICENSE.helium-linux"
install -m 644 LICENSE.ungoogled_chromium "$stage/LICENSE.ungoogled_chromium"
install -m 644 build/src/LICENSE "$stage/LICENSE.chromium"
install -m 644 "$out/gen/components/resources/about_credits.html" "$stage/THIRD-PARTY-CREDITS.html"
printf '%s\n' "$build_id" > "$stage/BUILD-ID"
printf 'Source: %s/%s/tree/%s\n' "$GITHUB_SERVER_URL" "$GITHUB_REPOSITORY" "$GITHUB_SHA" > "$stage/SOURCE"
strip --strip-unneeded "$stage/helium" "$stage/helium_crashpad_handler"
# Check the real executable with the same Debian userspace used for the build.
docker run --rm --network none --user "$(id -u):$(id -g)" \
  --env HOME=/tmp --mount "type=bind,source=$PWD/$stage,target=/app,readonly" \
  chromium-builder:trixie-slim /app/helium-motion-v1 --version
tar -C motion-dist -cf - "$name" | zstd -T2 -3 -o "motion-dist/$name.tar.zst"
(cd motion-dist && sha256sum "$name.tar.zst" > SHA256SUMS)
