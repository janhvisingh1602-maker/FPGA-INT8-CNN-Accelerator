#!/usr/bin/env python3
"""Run the supplied self-checking benches with optional Icarus Verilog."""
from pathlib import Path
import re
import shutil
import subprocess
import sys

ROOT = Path(__file__).resolve().parents[1]
RTL = sorted((ROOT / "rtl").rglob("*.v"))
TESTS = {"tb_mac_pe": 7, "tb_activation_unit": 8, "tb_cnn_top": 10}

def main():
    if not shutil.which("iverilog") or not shutil.which("vvp"):
        print("Install Icarus Verilog (iverilog and vvp), or use Vivado XSim.")
        return 2
    build = ROOT / "build" / "iverilog"
    build.mkdir(parents=True, exist_ok=True)
    failures = []
    for top, expected in TESTS.items():
        print(f"=== {top} ===", flush=True)
        executable = build / f"{top}.vvp"
        try:
            subprocess.run(["iverilog", "-g2012", "-s", top, "-o", str(executable),
                            *map(str, RTL), str(ROOT / "tb" / f"{top}.v")],
                           check=True, cwd=ROOT, timeout=120)
            result = subprocess.run(["vvp", str(executable)], text=True,
                                    stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                    cwd=ROOT / "tb", timeout=120)
            print(result.stdout)
            (build / f"{top}.log").write_text(result.stdout, encoding="utf-8")
            passed = re.search(rf"\b{expected}\s+PASSED,\s+0\s+FAILED\b", result.stdout)
            if result.returncode or not passed or re.search(r"\[(?:FAIL|TIMEOUT)\]", result.stdout):
                failures.append(top)
        except (subprocess.CalledProcessError, subprocess.TimeoutExpired) as exc:
            print(exc, file=sys.stderr)
            failures.append(top)
    print("Failed benches: " + (", ".join(failures) if failures else "none"))
    return int(bool(failures))

if __name__ == "__main__":
    sys.exit(main())
