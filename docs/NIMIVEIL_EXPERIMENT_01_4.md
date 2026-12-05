# Experiment 01.4 — LLVM/Clang and Android build dependency repair

Experiment 01.3 (run 47522934640) completed the Chromium image pull and patch application, retaining 57 GiB free. Its GN generation failed because third_party/llvm-build/Release+Asserts/cr_build_revision was absent. The earlier debug-fission assertion was not reported again.

This experiment adds a guarded toolchain preparation stage after patch application and before GN:
- Run Chromium's own version-matched Clang updater with the Linux host parameters used by the upstream Cromite pre-start script.
- Require a nonempty cr_build_revision and executable clang, clang++ and ld.lld; print the compiler version. Never synthesize a revision marker.
- Check the checkout's Android SDK platforms/build tools and NDK metadata; run configured gclient hooks if those checks fail, then revalidate the toolchain.
- Check GN and Siso availability, initialize available upstream vpython specifications and sync DevTools rollup dependencies using the existing Chromium script.
- Retain all earlier GN corrections, storage gates, two parallel compile jobs, and separate diagnostic and APK artifacts. The new toolchain stage requires 30 GiB remaining before GN. A 240-minute compile timeout leaves more headroom for dependency preparation within the hosted job limit.

The dependency checks are preliminary, not an exhaustive validation of the complete Android build graph. New dependency errors, disk exhaustion and hosted runner time limits remain possible. Compilation and install testing are not confirmed until actual artifacts and device tests exist. No application source or security patches intentionally changed, no paid resources provisioned, no permanent signing, and no changes to master or earlier experiments.
