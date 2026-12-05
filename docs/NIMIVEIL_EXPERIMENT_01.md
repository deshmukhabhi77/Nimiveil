# Nimiveil Experiment 01 — Android ARM64 baseline

Base Cromite source: 3724efc6ede3d2d94611c1fe71d1b090ebbb40a7
Chromium: 153.0.8010.37

## Scope

No application code, patches, package IDs, branding or upstream licenses changed. Preserve master.
The GitHub-hosted preflight checks runner capacity and published image manifests without pulling large images or launching a build.

## Build blockers

- Chromium Android requires at least 100 GB free disk; standard hosted runners advertise 14 GB SSD. A dedicated x86-64 Linux cloud builder with approximately 32 GB RAM and 250–300 GB free disk is a suggested starting point, not a tested minimum. Docker image extraction and build outputs may require more.
- Upstream CI uses custom ci/dev runners, shared Docker images, persistent output mounts and upstream signing secrets. Do not use those secrets or assume the runner exists.
- tools/images/cromite-source/Dockerfile clones uazo/cromite. A future modified build must fetch the exact Nimiveil commit instead; the upstream image is suitable only for an unchanged baseline.

## Baseline build procedure (not yet tested)

On a trusted, adequately provisioned Linux x86-64 cloud machine with Docker, first confirm the pinned image exists:

```bash
IMAGE=uazo/cromite-build:153.0.8010.37-3724efc6ede3d2d94611c1fe71d1b090ebbb40a7
docker manifest inspect "$IMAGE" >/dev/null
docker pull "$IMAGE"
```

Run the upstream-patched baseline only. Do not supply release signing keys. If GN reports a signing, preference seed, toolchain or other missing dependency, stop and diagnose rather than suppressing the failure.

```bash
docker run --name nimiveil-exp01-baseline \
  -e WORKSPACE=/home/lg/working_dir \
  -e HOME=/home/lg/working_dir \
  -e TARGET_ISDEBUG=true -e TARGET_OS=android \
  --entrypoint bash "$IMAGE" -lc '
    set -euo pipefail
    export PATH="$WORKSPACE/chromium/src/third_party/llvm-build/Release+Asserts/bin:$WORKSPACE/depot_tools:/usr/local/go/bin:$WORKSPACE/mtool/bin:$PATH"
    unset USE_KEYSTORE KEYSTORE_PASSWORD CROMITE_PREF_HASH_SEED_BIN
    cd "$WORKSPACE/chromium/src"
    gn gen --args="target_os = \"android\" target_cpu = \"arm64\" import(\"$WORKSPACE/cromite/build/cromite.gn_args\") chrome_pgo_phase = 0" out/nimiveil_exp01
    python3 "$WORKSPACE/depot_tools/siso.py" ninja -C out/nimiveil_exp01 chrome_public_apk --offline
    test -s out/nimiveil_exp01/apks/ChromePublic.apk
  '
docker cp nimiveil-exp01-baseline:/home/lg/working_dir/chromium/src/out/nimiveil_exp01/apks/ChromePublic.apk ./ChromePublic-exp01-arm64.apk
sha256sum ChromePublic-exp01-arm64.apk
```

The container is intentionally retained for diagnostics. If the image is unavailable, build the upstream Docker image chain using the pinned upstream commit on the dedicated builder. Do not substitute a different Chromium version.

This experimental APK retains the upstream package ID and may conflict with installed Cromite because of different signing. Test on a separate device/profile where appropriate; do not uninstall an existing browser without backing up data. Verify APK architecture and signing certificate, launch, browsing, tabs, ad blocking, permissions and location behavior before calling the baseline successful.

References:
- docs/HOW_TO_BUILD.md
- .github/workflows/build_cromite.yaml
- https://github.com/chromium/chromium/blob/main/docs/android_build_instructions.md
- https://docs.github.com/en/actions/reference/runners/github-hosted-runners

No paid resources provisioned. No APK produced or verified yet.
