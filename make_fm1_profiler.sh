#!/bin/bash
# Run on the PC. Makes fm1_profiler.zip: unzip into the ports folder, beside the emulator.
set -euo pipefail
rm -rf prof; mkdir -p prof/fm1emu/perf
podman run --rm --platform linux/arm64 -v "$PWD/prof/fm1emu/perf:/out:Z" docker.io/library/debian:bullseye bash -ec '
  printf "deb http://archive.debian.org/debian bullseye main\ndeb http://archive.debian.org/debian-security bullseye-security main\n" > /etc/apt/sources.list
  echo "Acquire::Check-Valid-Until false;" > /etc/apt/apt.conf.d/99archive
  apt-get update -qq
  apt-get install -y -qq linux-perf >/dev/null
  P=$(ls /usr/bin/perf_* | head -n1)
  cp "$P" /out/perf
  ldd "$P" | awk "/=> \//{print \$3}" | grep -vE "/(libc|libm|libdl|libpthread|librt)\.so" | xargs -I{} cp -L {} /out/'
cat > "prof/FM1 Profile.sh" <<'RUN'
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
RUN
chmod +x "prof/FM1 Profile.sh"
(cd prof && zip -qr ../fm1_profiler.zip .)
echo "Done: fm1_profiler.zip"
