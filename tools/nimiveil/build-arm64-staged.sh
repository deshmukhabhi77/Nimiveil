#!/usr/bin/env bash
# Staged ARM64 experiment. Run only on a trusted disposable Linux amd64 builder.
set -euo pipefail
cd "$(git rev-parse --show-toplevel)"
sha=$(git rev-parse HEAD)
version=$(tr -d '[:space:]' < build/RELEASE)
[[ "$sha" =~ ^[0-9a-f]{40}$ && "$version" =~ ^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$ ]]
[[ "$(uname -m)" == x86_64 ]]
image="uazo/chromium:$version"
name="nimiveil-exp014-$(cut -c1-12 <<<"$sha")-$$"
root=$(docker info --format '{{.DockerRootDir}}')
output="$PWD/nimiveil-exp014-output"
mkdir -p "$output"
report="$output/stages.txt"
: > "$report"
log() { printf '%s\n' "$*" | tee -a "$report"; }
free_gib() { df -Pk "$root" | awk 'NR==2 {print int($4/1048576)}'; }
gate() {
  local phase=$1 minimum=$2 free
  free=$(free_gib)
  log "$phase: $free GiB free (experimental minimum: $minimum GiB)"
  if (( free < minimum )); then
    log "BLOCKED: insufficient space at $phase; no APK produced."
    exit 2
  fi
}
cleanup() { docker rm -f "$name" >/dev/null 2>&1 || true; }
trap cleanup EXIT

# No second source image or Docker build layers; reuse the existing Chromium image.
gate before-pull 75
ram=$(awk '/^MemTotal:/ {print int($2/1048576)}' /proc/meminfo)
if (( ram < 12 )); then log "BLOCKED: RAM below 12 GiB"; exit 2; fi
log "RAM: $ram GiB; CPU: $(nproc)"
log "Pulling $image (large download)"
timeout 70m docker pull --platform linux/amd64 "$image"
digest=$(docker image inspect --format '{{index .RepoDigests 0}}' "$image")
log "Image digest: $digest"
log "Image reported size in bytes: $(docker image inspect --format '{{.Size}}' "$image")"
printf 'nimiveil_commit=%s\nchromium_version=%s\nsource_image=%s\n' "$sha" "$version" "$digest" > "$output/build-info.txt"
gate after-pull 40

docker run -d --name "$name" --platform linux/amd64 \
  -e WORKSPACE=/home/lg/working_dir -e HOME=/home/lg/working_dir \
  -e TARGET_OS=android -e TARGET_ISDEBUG=false -e DEPOT_TOOLS_UPDATE=0 \
  -e CIPD_CACHE_DIR=/home/lg/working_dir/.cipd_cache \
  -e VPYTHON_VIRTUALENV_ROOT=/home/lg/vpython_root \
  -e NIMIVEIL_SHA="$sha" --entrypoint sleep "$digest" infinity

# Avoid cloning a second copy of the fork from the network: stream the exact tracked revision.
git archive "$sha" | docker exec -i "$name" bash -c \
  'set -e; cd "$WORKSPACE"; test ! -e cromite; mkdir cromite; tar -xf - -C cromite'
log "Exact fork tree copied from $sha"

# Guard long-running stages against exhausting the disposable runner's filesystem.
guarded_exec() {
  local stage=$1 limit=$2 pid rc ticks=0
  shift 2
  docker exec -i "$name" bash -s -- "$@" <&0 >"$output/$stage.log" 2>&1 &
  pid=$!
  while kill -0 "$pid" 2>/dev/null; do
    if (( $(free_gib) < limit )); then
      log "BLOCKED: $stage stopped to retain $limit GiB free space."
      docker stop -t 5 "$name" >/dev/null 2>&1 || true
      wait "$pid" || true
      tail -n 40 "$output/$stage.log" || true
      exit 2
    fi
    sleep 15
    ticks=$((ticks + 1))
    if (( ticks % 4 == 0 )); then
      log "$stage running: $(free_gib) GiB free"
      tail -n 4 "$output/$stage.log" || true
    fi
  done
  rc=0
  wait "$pid" || rc=$?
  tail -n 80 "$output/$stage.log" || true
  if (( rc != 0 )); then log "FAILED: $stage exited with $rc"; exit "$rc"; fi
  log "Completed $stage"
}

guarded_exec patches 12 <<'INNER'
set -euo pipefail
export PATH="$WORKSPACE/chromium/src/third_party/llvm-build/Release+Asserts/bin:$WORKSPACE/depot_tools:/usr/local/go/bin:$PATH"
cd "$WORKSPACE"
test -d chromium/src
git -C chromium/src config user.name "Nimiveil Build"
git -C chromium/src config user.email "build@localhost"
# Avoid repeated automatic packing of the large disposable checkout during git am.
git -C chromium/src config gc.auto 0
git -C chromium/src config maintenance.auto false
# Preserve upstream patch order and all patch files. Do not omit security patches.
sudo apt-get update
sudo apt-get install -y sed
# Upstream script expects to run in WORKSPACE.
bash cromite/tools/images/cromite-source/apply-cromite-patches.sh
test ! -d chromium/src/.git/rebase-apply
git -C chromium/src log -1 --oneline
INNER
gate after-patches 35

guarded_exec toolchain 12 <<'INNER'
set -euo pipefail
export PATH="$WORKSPACE/chromium/src/third_party/llvm-build/Release+Asserts/bin:$WORKSPACE/depot_tools:/usr/local/go/bin:$PATH"
cd "$WORKSPACE/chromium/src"
mkdir -p "$CIPD_CACHE_DIR" "$VPYTHON_VIRTUALENV_ROOT"
printf '../../../../../usr/bin\n' > "$WORKSPACE/depot_tools/python3_bin_reldir.txt"
llvm=third_party/llvm-build/Release+Asserts
# Use Chromium's own version-pinned updater, never a fabricated revision file or distro clang.
python3 tools/clang/scripts/update.py --package=clang --host-os=linux --no-clear=true
test -s "$llvm/cr_build_revision"
test -x "$llvm/bin/clang"
test -x "$llvm/bin/clang++"
test -x "$llvm/bin/ld.lld"
printf 'Chromium clang revision: '
cat "$llvm/cr_build_revision"
"$llvm/bin/clang" --version
# The source image may lack the post-patch dependencies installed by upstream pre-start.
# Validate the Android SDK/NDK from the pinned checkout; run configured hooks only if missing.
android_ready() {
  [[ -d third_party/android_sdk/public/platforms && -d third_party/android_sdk/public/build-tools ]] &&
  [[ -n "$(find third_party/android_sdk/public/platforms -name android.jar -print -quit)" ]] &&
  [[ -n "$(find third_party/android_sdk/public/build-tools -type f -name apksigner -print -quit)" ]] &&
  [[ -d third_party/android_ndk && -n "$(find third_party/android_ndk -name source.properties -print -quit)" ]]
}
if ! android_ready; then
  echo "Android SDK/NDK incomplete; invoking checkout-defined dependency hooks."
  gclient runhooks
fi
android_ready
find third_party/android_sdk/public/platforms -name android.jar -print
find third_party/android_ndk -name source.properties -print -quit
# Hooks can change toolchain assets: recheck rather than assuming the revision survived.
test -s "$llvm/cr_build_revision"
"$llvm/bin/clang" --version
command -v gn
test -f "$WORKSPACE/depot_tools/siso.py"
gn --version
# Prime Chromium's Python environments using the same specs as Cromite's pre-start.
for spec in .vpython3 ../../depot_tools/.vpython3 third_party/angle/.vpython3 third_party/catapult/.vpython3 third_party/webrtc/.vpython3 v8/.vpython3 v8/tools/.vpython3 tools/flags/.vpython3 third_party/dawn/.vpython3; do
  if [[ -f "$spec" ]]; then
    echo "Initializing vpython: $spec"
    vpython3 -vpython-spec "$spec" -vpython-root "$VPYTHON_VIRTUALENV_ROOT" -vpython-tool install
  fi
done
# Prepare DevTools dependencies in the same way as upstream's build image.
if [[ -f third_party/devtools-frontend/src/scripts/deps/sync_rollup_libs.py ]]; then
  (cd third_party/devtools-frontend/src && vpython3 scripts/deps/sync_rollup_libs.py)
fi
echo "Version-matched toolchain and Android dependency checks passed."
INNER
gate after-toolchain 30

guarded_exec gn 12 <<'INNER'
set -euo pipefail
export PATH="$WORKSPACE/chromium/src/third_party/llvm-build/Release+Asserts/bin:$WORKSPACE/depot_tools:/usr/local/go/bin:$PATH"
unset USE_KEYSTORE KEYSTORE_PASSWORD CROMITE_PREF_HASH_SEED_BIN
cd "$WORKSPACE/chromium/src"
printf '../../../../../usr/bin\n' > "$WORKSPACE/depot_tools/python3_bin_reldir.txt"
mkdir -p out/nimiveil_arm64
{
  printf 'target_os = "android"\ntarget_cpu = "arm64"\n'
  cat "$WORKSPACE/cromite/build/cromite.gn_args"
  printf '\nchrome_pgo_phase = 0\nis_official_build = false\nis_debug = false\nsymbol_level = 0\nblink_symbol_level = 0\nuse_debug_fission = false\ngenerate_linker_map = false\n'
} > out/nimiveil_arm64/args.gn
gn gen out/nimiveil_arm64
gn args out/nimiveil_arm64 --list=use_debug_fission
gn args out/nimiveil_arm64 --list=symbol_level
INNER
gate after-gn 30

guarded_exec compile 12 <<'INNER'
set -euo pipefail
export PATH="$WORKSPACE/chromium/src/third_party/llvm-build/Release+Asserts/bin:$WORKSPACE/depot_tools:/usr/local/go/bin:$WORKSPACE/mtool/bin:$PATH"
cd "$WORKSPACE/chromium/src"
# Two jobs on the 15 GiB runner; no desktop, WebView, bundle or symbol archive.
timeout 240m python3 "$WORKSPACE/depot_tools/siso.py" ninja -C out/nimiveil_arm64 -j 2 chrome_public_apk --offline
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

docker cp "$name:/home/lg/working_dir/chromium/src/out/nimiveil_arm64/apks/ChromePublic.apk" "$output/Nimiveil-exp01.4-arm64.apk"
(cd "$output" && sha256sum Nimiveil-exp01.4-arm64.apk > SHA256SUMS)
log "APK VERIFIED: Nimiveil-exp01.4-arm64.apk"
