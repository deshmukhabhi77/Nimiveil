# Nimiveil Experiment 01.3 — GN configuration repair

## Previous run
Experiment 01.2, run 47499745468, successfully pulled the Chromium image, transferred the exact fork tree and completed upstream patch application. Free space was 106 GiB before pulling, 65 GiB after pulling and 61 GiB after patches. GN failed at compiler.gni because debug fission requires symbol_level >= 1. Compilation did not start.

## Changes
- Override use_debug_fission=false together with symbol_level=0 and blink_symbol_level=0 for the experimental optimized APK; retain upstream runtime features and all patches.
- Report effective GN arguments after successful generation.
- Disable automatic Git maintenance and gc.auto in the temporary Chromium checkout to avoid repeated packing during patch application. The upstream patch order and explicit maintenance commands remain unchanged.
- Keep the measured disk gates, two compilation jobs and 12 GiB emergency reserve. A blocked gate now returns nonzero, distinguishing an unavailable build from success.
- Allow up to 270 minutes for compilation within the 350-minute hosted job, and emit periodic stage logs.
- Upload diagnostic logs separately; only upload the APK after signature and ARM64 native-library verification.

The goal is to pass GN and attempt compilation on the free hosted runner. The proposed GN fix is not verified until the new run passes it. Further missing tools, dependency errors, memory, disk or time limits may block compilation. No paid resources, browser rebranding, permanent signing or changes to master or prior branches. The experimental APK keeps the upstream package ID.
