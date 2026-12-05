# Experiment 01.2 — measured storage and staged compilation

Run 47499378669 for Experiment 01.1 showed 103 GiB free after SDK cleanup, 15 GiB RAM, 4 CPU cores and a 19.83 GiB compressed Chromium image. The previous 200 GiB threshold skipped compilation. No APK exists.

This experiment uses a disposable GitHub-hosted runner and the matching upstream Chromium source image directly. It measures the image's reported size and actual filesystem space after pulling it, then attempts exact fork patch application, GN generation and ARM64 compilation in one temporary container, if each stage has adequate headroom. It does not build additional Docker images, copy out an entire source tree, or compile Windows, Linux, WebView or an Android bundle. The fork tree is streamed from the checked-out commit, rather than cloned again.

The experimental minimums are 75 GiB before pulling, 40 GiB after pulling, 35 GiB after patching and 30 GiB after GN generation, with a 12 GiB low-space stop during long container stages. These are exploratory safeguards, not proven sufficient build requirements. Pulling the image can still fail or exceed disk capacity; the runner's job deadline may also prevent a full Chromium build. Compilation uses two jobs, reduced symbols, no PGO and nonofficial optimized settings. No security patches are deliberately removed. The upstream image still contains some desktop dependencies; no unsafe deletion of Chromium dependencies is attempted.

A successful workflow can be a diagnostic-only run if the safeguards block compilation. Check the stages report and the separate APK artifact before claiming build success. Failure logs are uploaded even when a step fails, subject to available runner space.

The APK retains Cromite's package ID and experimental signing; it is not a production release. No paid resources are provisioned. If this route fails, a trusted larger existing Linux machine or an explicitly authorized cloud runner with ample disk and RAM is the next realistic path. Free third-party cloud capacity is not assumed or verified. Do not bypass hosted CI limits or expose signing credentials to untrusted workflows.

Master and previous experiment branches remain unchanged.
