#!/bin/bash
cd "$(cd "$(dirname "$0")" && pwd)/fm1emu" || exit 1
exec > profile.txt 2>&1
chmod +x perf/perf fm1-live
export LD_LIBRARY_PATH="$PWD/perf"
FW=$(ls firmware/*.fwsc | head -n1)
SUDO=""; [ "$(id -u)" = 0 ] || SUDO="sudo --preserve-env=LD_LIBRARY_PATH"
$SUDO perf/perf record -F 499 -o /tmp/fm1.perf ./fm1-live --fwsc "$FW" --bench 5000
echo "=== by module"
$SUDO perf/perf report -i /tmp/fm1.perf --sort dso 2>&1 | head -n 30
echo "=== by function"
$SUDO perf/perf report -i /tmp/fm1.perf --sort dso,sym 2>&1 | head -n 60
