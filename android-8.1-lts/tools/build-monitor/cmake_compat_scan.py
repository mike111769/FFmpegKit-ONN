#!/usr/bin/env python3
from pathlib import Path
from datetime import datetime
import shutil
import subprocess
import sys

ROOT = Path.cwd()
STAMP = datetime.now().strftime("%Y%m%d-%H%M%S")
BACKUPS = ROOT / "prebuilt/.build-backups/cmake-compat" / STAMP
LOG = ROOT / "tools/build-monitor/cmake-compat-repairs.log"
POLICY = "-DCMAKE_POLICY_VERSION_MINIMUM=3.5"
MAKE = "-DCMAKE_MAKE_PROGRAM=/usr/bin/make"

changes = []
findings = []
failures = []

def backup(path):
    dest = BACKUPS / path.relative_to(ROOT)
    dest.parent.mkdir(parents=True, exist_ok=True)
    shutil.copy2(path, dest)
    return dest

def save(path, original, updated, kind):
    if original == updated:
        return
    saved = backup(path)
    path.write_text(updated)
    if path.suffix == ".sh":
        check = subprocess.run(["bash", "-n", str(path)],
                               capture_output=True, text=True)
        valid = check.returncode == 0
    else:
        check = subprocess.run(
            ["tclsh"],
            input=f"set f [open {{{path}}} r]\nset s [read $f]\nclose $f\n"
                  "if {![info complete $s]} {exit 1}\n",
            capture_output=True, text=True
        )
        valid = check.returncode == 0

    if not valid:
        shutil.copy2(saved, path)
        failures.append(f"RESTORED (syntax check failed): {path}")
        return
    changes.append(f"REPAIRED ({kind}): {path}")

print("TABLO SIGNAL TOOLBOX - CMAKE COMPATIBILITY SCAN")
print("Scanning Android build scripts and source configure wrappers...")
print()

# Scan direct CMake commands in Android shell build scripts.
for path in sorted((ROOT / "scripts/android").glob("*.sh")):
    original = path.read_text(errors="replace")
    lines = original.splitlines(keepends=True)
    updated = []
    i = 0
    while i < len(lines):
        line = lines[i]
        stripped = line.lstrip()
        if stripped.startswith("cmake ") or stripped.startswith("cmake\\"):
            block = [line]
            j = i
            while block[-1].rstrip().endswith("\\") and j + 1 < len(lines):
                j += 1
                block.append(lines[j])
            joined = "".join(block)
            if POLICY not in joined:
                indent = line[:len(line) - len(stripped)]
                newline = "\n" if line.endswith("\n") else ""
                first = line.rstrip("\n")
                first = first.replace("cmake", "cmake " + POLICY, 1)
                if MAKE not in joined:
                    first = first.replace(POLICY, POLICY + " " + MAKE, 1)
                block[0] = first + newline
                findings.append(f"CMake invocation: {path}:{i+1}")
            elif MAKE not in joined and "CMAKE_MAKE_PROGRAM" in original:
                pass
            updated.extend(block)
            i = j + 1
        else:
            updated.append(line)
            i += 1
    save(path, original, "".join(updated), "CMake invocation flags")

# Scan configure wrappers for Tcl's hidden "set cmd [list cmake ...]" form.
for path in sorted((ROOT / "src").glob("*/configure")):
    try:
        original = path.read_text()
    except (UnicodeDecodeError, OSError):
        continue
    updated = original
    target = "set cmd [list cmake $here {*}$cmakeopt]"
    if target in updated:
        replacement = (
            "set cmd [list cmake $here " + POLICY + " " + MAKE +
            " {*}$cmakeopt]"
        )
        updated = updated.replace(target, replacement)
        findings.append(f"Tcl CMake wrapper: {path}")
        save(path, original, updated, "Tcl wrapper flags")

print("===== FINDINGS =====")
for item in findings:
    print("FOUND:", item)
if not findings:
    print("No matching CMake invocations found.")

print()
print("===== REPAIRS =====")
for item in changes:
    print("PASS:", item)
if not changes:
    print("No files needed modification.")

for item in failures:
    print("FAIL:", item)

print()
print("===== CMAKE MINIMUM VERSION AUDIT =====")
for path in sorted((ROOT / "src").glob("*/CMakeLists.txt")):
    try:
        data = path.read_text(errors="replace")
    except OSError:
        continue
    for number, line in enumerate(data.splitlines(), 1):
        if "cmake_minimum_required" in line.lower():
            print(f"{path}:{number}: {line.strip()}")
            break

LOG.parent.mkdir(parents=True, exist_ok=True)
with LOG.open("a") as f:
    f.write(f"\n=== {STAMP} ===\n")
    for item in findings + changes + failures:
        f.write(item + "\n")

print()
print("Backup directory:", BACKUPS if changes else "No changes made")
print("Repair log:", LOG)
print("Scan complete.")
sys.exit(1 if failures else 0)
