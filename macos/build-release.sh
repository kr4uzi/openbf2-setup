#!/bin/bash
# Non-interactive release build for CI: universal setup app with the universal
# native client embedded, tests, and the DMG. No downloads, no installs.
#
#   macos/build-release.sh CLIENT_DIR OUTPUT.dmg [BUILD_DIR]
#
# CLIENT_DIR must satisfy docs/client-artifact.md (bf2_client, libdice_py.dylib,
# libaidll.dylib, libopenal.1.dylib, each arm64 + x86_64, and the OpenAL Soft
# licence material). OUTPUT.dmg must not exist. BUILD_DIR
# defaults to openbf2-setup-build beside OUTPUT.dmg and may be reused between
# runs; relative OUTPUT.dmg and BUILD_DIR are resolved against the current
# directory. SETUP_SIGN_IDENTITY selects a codesign identity; unset means ad-hoc.
# SETUP_BOOST_ROOT, SETUP_QT_ROOT (a universal Qt 6.5+, e.g. ~/Qt/6.8.3/macos) and
# SETUP_SDL3_ROOT (a universal SDL3 3.2+) locate the toolchains when not installed.
# OPENBF2_RELEASE is the OpenBF2 release, such as 0.3.0-rc2 (the engine's tag without its v), which Finder shows for
# the app; unset means 0.0.0-dev. The setup's own version (CMakeLists.txt) is the bundle version.
# Opt-in owner/media tests stay off: their environment variables are cleared.
set -euo pipefail
if [[ $# != 2 && $# != 3 ]]; then
  echo 'Usage: build-release.sh CLIENT_DIR OUTPUT.dmg [BUILD_DIR]' >&2
  exit 2
fi
repo=$(cd "$(dirname "$0")/.." && pwd -P)
fail() { echo "build-release: $*" >&2; exit 1; }
client=$(cd "$1" && pwd -P) || fail "client directory not found: $1"
output=$2
mkdir -p "$(dirname "$output")"
output="$(cd "$(dirname "$output")" && pwd -P)/$(basename "$output")"
# Every path handed to cmake and TMPDIR must be absolute: CMake's try_compile
# and the compiler run in other directories, so a relative BUILD_DIR (relative
# to this shell's cwd) would leave them with a TMPDIR that does not exist there.
build=${3:-$(dirname "$output")/openbf2-setup-build}
mkdir -p "$build"
build=$(cd "$build" && pwd -P)
scratch="$build/scratch"
if [[ -n "${SETUP_RELEASE_PRINT_PATHS:-}" ]]; then
  # Test hook: show the resolved paths and stop before any validation or build.
  printf 'client=%s\noutput=%s\nbuild=%s\nscratch=%s\n' "$client" "$output" "$build" "$scratch"
  exit 0
fi
[[ ! -e "$output" ]] || fail "output already exists: $output"
for item in bf2_client libdice_py.dylib libaidll.dylib libopenal.1.dylib; do
  [[ -f "$client/$item" ]] || fail "missing client artifact: $client/$item"
  /usr/bin/lipo "$client/$item" -verify_arch arm64 x86_64 || fail "client artifact is not universal: $item"
done
command -v cmake >/dev/null || fail 'cmake not found'
command -v cargo >/dev/null || fail 'cargo not found (both Apple Rust targets must be installed)'
jobs=$(/usr/sbin/sysctl -n hw.ncpu)
mkdir -p "$scratch"
export TMPDIR="$scratch"
echo "== configure ($build)"
cmake -S "$repo" -B "$build" -DCMAKE_BUILD_TYPE=Release \
  -DCMAKE_OSX_ARCHITECTURES='arm64;x86_64' -DSETUP_SCRATCH="$scratch" \
  -DSETUP_CLIENT_ARTIFACT="$client" -DSETUP_CLIENT_ALLOW_THIN=OFF \
  ${SETUP_BOOST_ROOT:+-DSETUP_BOOST_ROOT="$SETUP_BOOST_ROOT"} \
  ${SETUP_QT_ROOT:+-DSETUP_QT_ROOT="$SETUP_QT_ROOT"} \
  ${SETUP_SDL3_ROOT:+-DSETUP_SDL3_ROOT="$SETUP_SDL3_ROOT"} \
  -DOPENBF2_RELEASE="${OPENBF2_RELEASE:-}"
echo "== build"
cmake --build "$build" -j"$jobs"
app="$build/macos/OpenBF2.app"
# The build signs the embedded client ad hoc, which rewrites each Mach-O, so the files cannot be compared
# byte for byte. embed-client.sh records the hashes of what it copied; the artifact must match that record.
record="$app/Contents/Resources/Setup/client-artifact.sha256"
[[ -f "$record" ]] || fail "the build did not record the embedded client ($record)"
(cd "$client" && /usr/bin/shasum -a 256 --status -c "$record") || fail 'the embedded client is not the given artifact'
# Signing leaves resources as they are: the OpenAL Soft licence material must equal the artifact's, file for file.
openal="$app/Contents/Resources/OpenAL-Soft"
[[ -d "$openal" ]] || fail "the build did not embed the OpenAL Soft licence material ($openal)"
(cd "$openal" && /usr/bin/find . -type f | /usr/bin/sort) > "$scratch/openal-files.txt"
(cd "$client" && /usr/bin/find . -path ./OpenAL-Soft-NOTICE.txt -o -path ./licenses/OpenAL-Soft-COPYING.txt -o -path './licenses/OpenAL-Soft-patches/*.patch' -o -path './openal-soft-*.tar.bz2' | /usr/bin/sort) > "$scratch/openal-expected.txt"
/usr/bin/cmp -s "$scratch/openal-files.txt" "$scratch/openal-expected.txt" || fail 'the embedded OpenAL Soft licence material lists other files than the artifact'
while IFS= read -r file; do
  /usr/bin/cmp -s "$client/$file" "$openal/$file" || fail "the embedded OpenAL Soft file differs from the artifact: $file"
done < "$scratch/openal-files.txt"
echo "== test"
# -u clears the opt-in media/key tests so CI never needs proprietary inputs.
env -u SETUP_TEST_ISO -u BF2_TEST_KEY -u BF2SF_TEST_KEY -u BF2CC_TEST_KEY \
  ctest --test-dir "$build" --output-on-failure -j"$jobs"
echo "== dmg"
SETUP_SIGN_IDENTITY="${SETUP_SIGN_IDENTITY:--}" /bin/bash "$repo/macos/build-dmg.sh" "$app" "$output"
/usr/bin/hdiutil verify -quiet "$output"
/usr/bin/shasum -a 256 "$output" | /usr/bin/tee "$output.sha256"
echo "build-release: done ($output)"
