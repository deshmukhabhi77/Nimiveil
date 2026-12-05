#!/usr/bin/env bash
# Run on a trusted Linux x86_64 Docker host with adequate disk and RAM.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
repo_url=https://github.com/deshmukhabhi77/Nimiveil.git
sha=$(git rev-parse HEAD)
version=$(tr -d '[:space:]' < build/RELEASE)
[[ "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$sha" =~ ^[0-9a-f]{40}$ ]]
[[ "$(uname -m)" == x86_64 ]]
image="uazo/chromium:$version"
container="nimiveil-arm64-$(echo "$sha" | cut -c1-12)-$$"
output="$PWD/nimiveil-artifacts"
mkdir -p "$output"

# Conservative gates, not promises of sufficient resources.
docker_root=$(docker info --format '{{.DockerRootDir}}')
free_kib=$(df -Pk "$docker_root" | awk 'NR==2 {print $4}')
ram_kib=$(awk '/^MemTotal:/ {print $2}' /proc/meminfo)
if (( free_kib < 200*1024*1024 || ram_kib < 12*1024*1024 )); then
  echo "Build blocked: require at least 200 GiB free Docker storage and 12 GiB RAM."
  exit 2
fi

docker pull "$image"
digest=$(docker image inspect --format '{{index .RepoDigests 0}}' "$image")
echo "Source image digest: $digest"
printf 'nimiveil_commit=%s\nchromium_version=%s\nsource_image=%s\n' "$sha" "$version" "$digest" > "$output/build-info.txt"
trap 'docker rm -f "$container" >/dev/null 2>&1 || true' EXIT
docker run -d --name "$container" --platform linux/amd64 \
  -e WORKSPACE=/home/lg/working_dir \
  -e HOME=/home/lg/working_dir \
  -e TARGET_OS=android \
  -e TARGET_ISDEBUG=false \
  -e DEPOT_TOOLS_UPDATE=0 \
  -e NIMIVEIL_REPO="$repo_url" -e NIMIVEIL_SHA="$sha" \
  --entrypoint sleep "$digest" infinity

docker exec "$container" bash -s <<'INNER'
set -euo pipefail
export PATH="$WORKSPACE/chromium/src/third_party/llvm-build/Release+Asserts/bin:$WORKSPACE/depot_tools:/usr/local/go/bin:$PATH"
unset USE_KEYSTORE KEYSTORE_PASSWORD CROMITE_PREF_HASH_SEED_BIN
cd "$WORKSPACE"
test -d chromium/src
test ! -e cromite
git init cromite
git -C cromite remote add origin "$NIMIVEIL_REPO"
git -C cromite fetch --depth=1 origin "$NIMIVEIL_SHA"
git -C cromite checkout --detach FETCH_HEAD
test "$(git -C cromite rev-parse HEAD)" = "$NIMIVEIL_SHA"
git -C chromium/src config user.name "Nimiveil Build"
git -C chromium/src config user.email "build@localhost"
# Use upstream patch order and exact fork revision; stop on patch failure.
sudo apt-get update
sudo apt-get install -y sed
bash cromite/tools/images/cromite-source/apply-cromite-patches.sh
cd chromium/src
printf '../../../../../usr/bin\n' > "$WORKSPACE/depot_tools/python3_bin_reldir.txt"
mkdir -p out/nimiveil_arm64
{
  printf 'target_os = "android"\ntarget_cpu = "arm64"\n'
  cat "$WORKSPACE/cromite/build/cromite.gn_args"
  # Optimized experimental build; no unavailable PGO profile or upstream key.
  printf '\nchrome_pgo_phase = 0\nis_official_build = false\nis_debug = false\nsymbol_level = 0\nblink_symbol_level = 0\ngenerate_linker_map = false\n'
} > out/nimiveil_arm64/args.gn
gn gen out/nimiveil_arm64
# Limit jobs on memory-constrained runners. Avoid bundles, WebView, desktop, and symbol archives.
jobs=$(nproc)
(( jobs <= 8 )) || jobs=8
python3 "$WORKSPACE/depot_tools/siso.py" ninja -C out/nimiveil_arm64 -j "$jobs" chrome_public_apk --offline
apk=out/nimiveil_arm64/apks/ChromePublic.apk
test -s "$apk"
signer=$(find third_party/android_sdk/public/build-tools -type f -name apksigner | sort -V | tail -1)
test -n "$signer"
"$signer" verify --verbose --print-certs "$apk"
python3 - "$apk" <<'PY'
import sys, zipfile
with zipfile.ZipFile(sys.argv[1]) as z:
    assert any(n.startswith("lib/arm64-v8a/") and n.endswith(".so") for n in z.namelist()), "Missing ARM64 native code"
PY
INNER

docker cp "$container:/home/lg/working_dir/chromium/src/out/nimiveil_arm64/apks/ChromePublic.apk" "$output/Nimiveil-exp01.1-arm64.apk"
(cd "$output" && sha256sum Nimiveil-exp01.1-arm64.apk > SHA256SUMS)
echo "APK generated and checked: $output/Nimiveil-exp01.1-arm64.apk"
