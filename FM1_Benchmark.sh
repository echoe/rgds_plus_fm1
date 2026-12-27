#!/bin/bash
# Put next to "FM1 Emulator.sh". Results: fm1emu/bench.txt
cd "$(cd "$(dirname "$0")" && pwd)/fm1emu" || exit 1
exec > bench.txt 2>&1
chmod +x fm1-live
uname -m; nproc
grep . /sys/devices/system/cpu/cpu*/cpufreq/scaling_{governor,cur_freq,max_freq}
for fw in firmware/*.fwsc; do
  for mhz in 240 100; do
    echo "=== $fw, $mhz MHz, JIT with profile"
    FM1_BENCH_ROUTES=1 timeout 240 ./fm1-live --fwsc "$fw" --mhz $mhz --bench 10000
  done
  echo "=== $fw, 240 MHz, no JIT"
  FM1_NO_JIT=1 timeout 240 ./fm1-live --fwsc "$fw" --bench 3000
done
