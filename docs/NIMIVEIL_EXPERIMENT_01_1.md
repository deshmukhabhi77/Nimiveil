# Experiment 01.1 — ARM64 build from our fork

## Findings from Experiment 01
Run 47498985049 measured 4 CPUs, 15 GiB RAM, and 85 GiB free disk.
The upstream build-deps and Chromium source manifests were accessible, but the commit-specific Cromite source and build manifests were not found.

## Approach
- Preserve master and experiment-01; all changes are on experiment-01.1.
- Use uazo/chromium at the version in build/RELEASE, record its resolved digest.
- Fetch this repository's exact checked-out commit inside the container; apply the existing ordered patches. Do not depend on either missing Cromite image.
- Build only chrome_public_apk for arm64, using nonofficial optimized settings, no PGO, reduced debug symbols and limited parallelism. No release keys. No application patches or security features intentionally changed.
- Use a single disposable container instead of creating additional huge patched-source image layers.
- Verify the resulting signature and ARM64 native code, and save an APK, checksum and source metadata only on successful compilation.

## GitHub-hosted experiment
The push workflow cleans selected unused preinstalled SDKs on the disposable hosted runner, checks image availability, and measures Docker storage. It attempts compilation only with at least 200 GiB available storage and 12 GiB RAM. These are conservative planning gates, not guaranteed requirements. A green run that skips compilation is NOT an APK build success.

If the hosted runner is insufficient, use a trusted Linux x86-64 cloud host with Docker, ideally 16 cores, 32+ GiB RAM, and 300+ GiB free storage. No paid host has been provisioned. Clone this branch and run:
```bash
git clone --branch experiment-01.1 --single-branch https://github.com/deshmukhabhi77/Nimiveil.git
cd Nimiveil
bash tools/nimiveil/build-arm64.sh
```
The helper removes only its own named build container on exit. A fresh build may require more storage or additional toolchain initialization; diagnose actual errors instead of ignoring them. The current script has not yet been tested against the full image.
Do not expose a personal self-hosted runner or signing secrets to untrusted pull requests in this public repository.

## Testing
This experimental APK still uses org.cromite.cromite and non-production signing. It may conflict with installed Cromite; use a separate test device or backed-up environment. Verify startup, browsing, ad blocking, tabs, and location permission before rebranding. Preserve all licenses and notices.

No production release, no permanent signing, and no changes to master in this experiment.
