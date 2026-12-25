# Zijin official Android 14 kernel build

This directory is self-contained inside the kernel tree. The GitHub Actions
workflow is `.github/workflows/build-zijin-a14.yml`.

The workflow checks out this repository directly (no external kernel source
checkout and no patch applying), fetches the pinned Android Clang r383902b1
toolchain outside Git history, and runs:

```sh
bash scripts/zijin-a14/build.sh
```

The script builds out-of-tree into `out/` and writes flashable artifacts to
`dist/`. It builds only the kernel image by default. Optional module builds
are still available through the workflow's `build_modules` input.

The resulting `dist/Image` targets:

```text
5.4.274-qgki-g07a0d7446d58
```

Current integrated hardware support includes display/touch, USB, battery,
camera, audio, vibration and built-in qca6750 WLAN. Build options and the
stock-ABI metadata are in `build.sh`, `check_abi.py` and `data/`.
