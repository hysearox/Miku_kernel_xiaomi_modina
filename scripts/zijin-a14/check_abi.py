#!/usr/bin/env python3
"""Compare a Blooming build's static symbol contract with stock A14 modules.

This is deliberately a *static* check. It cannot prove that a module loads,
only identify vermagic/export/CRC mismatches before spending a device reboot.
"""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path


def parse_symvers(path: Path) -> dict[str, tuple[int, str]]:
    exports: dict[str, tuple[int, str]] = {}
    for line in path.read_text(encoding="utf-8", errors="replace").splitlines():
        if not line.strip():
            continue
        fields = line.split()
        if len(fields) < 4 or not fields[0].startswith("0x"):
            continue
        exports[fields[1]] = (int(fields[0], 16), fields[2])
    return exports


def parse_config(path: Path) -> dict[str, str]:
    config: dict[str, str] = {}
    for raw in path.read_text(encoding="utf-8", errors="replace").splitlines():
        line = raw.strip()
        if line.startswith("CONFIG_") and "=" in line:
            key, value = line.split("=", 1)
            config[key] = value
        elif line.startswith("# CONFIG_") and line.endswith(" is not set"):
            config[line[2 : -len(" is not set")].strip()] = "n"
    return config


def main() -> None:
    parser = argparse.ArgumentParser()
    parser.add_argument("--metadata", required=True, type=Path)
    parser.add_argument("--symvers", required=True, type=Path)
    parser.add_argument("--config", required=True, type=Path)
    parser.add_argument("--release", required=True)
    parser.add_argument("--system-map", type=Path)
    parser.add_argument("--out", type=Path)
    args = parser.parse_args()

    stock = json.loads(args.metadata.read_text(encoding="utf-8"))
    exports = parse_symvers(args.symvers)
    config = parse_config(args.config)
    report: dict = {
        "target_release": args.release,
        "symvers_export_count": len(exports),
        "config_checks": {},
        "modules": [],
    }

    required_config = {
        "CONFIG_MODVERSIONS": "y",
        "CONFIG_MODULE_UNLOAD": "y",
        "CONFIG_PREEMPT": "y",
        "CONFIG_CFI_CLANG": "y",
        "CONFIG_LTO_CLANG": "y",
        "CONFIG_IKCONFIG": "y",
        "CONFIG_IKCONFIG_PROC": "y",
        "CONFIG_LOCALVERSION_AUTO": "n",
        "CONFIG_CMDLINE_EXTEND": "y",
    }
    failed_config = []
    for key, expected in required_config.items():
        actual = config.get(key)
        report["config_checks"][key] = {"expected": expected, "actual": actual}
        if actual != expected:
            failed_config.append(key)
    report["config_cmdline"] = config.get("CONFIG_CMDLINE", "")
    report["config_localversion"] = config.get("CONFIG_LOCALVERSION", "")
    report["failed_config_checks"] = failed_config

    boot_verdict = {"module": "boot/msm_drm.ko", "all_crc_present_and_equal": False}
    for item in stock:
        name = item["file"]
        modinfo = item.get("modinfo", {})
        vermagic = modinfo.get("vermagic", "")
        release_token = vermagic.split(" ", 1)[0] if vermagic else ""
        matched, missing, mismatched = [], [], []
        for symbol, crc in item.get("crc_entries", []):
            found = exports.get(symbol)
            if found is None:
                missing.append(symbol)
            elif (crc & 0xFFFFFFFF) != (found[0] & 0xFFFFFFFF):
                mismatched.append(
                    {"symbol": symbol, "stock": f"0x{crc & 0xffffffff:08x}", "build": f"0x{found[0] & 0xffffffff:08x}"}
                )
            else:
                matched.append(symbol)
        entry = {
            "file": name,
            "vermagic": vermagic,
            "vermagic_release_matches_target": release_token == args.release,
            "version_entries": len(item.get("crc_entries", [])),
            "crc_matched": len(matched),
            "crc_missing": len(missing),
            "crc_mismatched": len(mismatched),
            "missing_symbols": missing[:80],
            "mismatched_symbols": mismatched[:80],
        }
        report["modules"].append(entry)
        if name == boot_verdict["module"]:
            boot_verdict.update(
                {
                    "vermagic_release_matches_target": entry["vermagic_release_matches_target"],
                    "crc_missing": len(missing),
                    "crc_mismatched": len(mismatched),
                    "all_crc_present_and_equal": len(missing) == 0 and len(mismatched) == 0,
                }
            )
    report["boot_stock_module_verdict"] = boot_verdict
    if args.system_map:
        symbol_names = {
            line.split()[-1]
            for line in args.system_map.read_text(encoding="utf-8", errors="replace").splitlines()
            if len(line.split()) >= 3
        }
        builtin_probes = ("msm_drm_register", "sde_kms_init", "mi_disp_register_client")
        report["builtin_display_symbols"] = {
            probe: any(name.startswith(probe) for name in symbol_names)
            for probe in builtin_probes
        }

    text = json.dumps(report, indent=2)
    if args.out:
        args.out.parent.mkdir(parents=True, exist_ok=True)
        args.out.write_text(text, encoding="utf-8")
    print(f"target release: {args.release}")
    print(f"exports in Module.symvers: {len(exports)}")
    print(f"failed critical config checks: {failed_config or 'none'}")
    print("configured CONFIG_CMDLINE:", report["config_cmdline"])
    for entry in report["modules"]:
        print(
            f"{entry['file']:40s} vermagic={'match' if entry['vermagic_release_matches_target'] else 'DIFFERENT'} "
            f"matched={entry['crc_matched']} missing={entry['crc_missing']} mismatched={entry['crc_mismatched']}"
        )
    print("boot msm_drm verdict:", json.dumps(boot_verdict, ensure_ascii=False))
    if "builtin_display_symbols" in report:
        print("built-in display symbols:", json.dumps(report["builtin_display_symbols"]))


if __name__ == "__main__":
    main()
