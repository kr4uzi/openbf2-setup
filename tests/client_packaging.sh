#!/bin/bash
# Synthetic native fixtures only. No game/client code is run.
set -euo pipefail
scratch=$1
macos=$2
fixture=$(mktemp -d "$scratch/client-packaging.XXXXXX")
trap 'rm -rf "$fixture"' EXIT
export TMPDIR="$fixture"
mkdir "$fixture/source" "$fixture/destination"
printf '%s\n' 'int fixture_symbol(void) { return 0; }' > "$fixture/library.c"
printf '%s\n' 'extern int fixture_symbol(void); int main(void) { return fixture_symbol(); }' > "$fixture/main.c"
for item in libdice_py.dylib libaidll.dylib libopenal.1.dylib; do
  /usr/bin/clang -arch arm64 -arch x86_64 -dynamiclib "$fixture/library.c" -Wl,-install_name,"@rpath/$item" -Wl,-rpath,@loader_path -o "$fixture/source/$item"
done
/usr/bin/clang -arch arm64 -arch x86_64 "$fixture/main.c" "$fixture/source/libdice_py.dylib" -Wl,-rpath,@loader_path -o "$fixture/source/bf2_client"
printf '%s\n' 'must not overwrite host' > "$fixture/source/Info.plist"
# OpenAL Soft licence material, synthetic text with the client folder's layout
mkdir -p "$fixture/source/licenses/OpenAL-Soft-patches"
printf '%s\n' notice > "$fixture/source/OpenAL-Soft-NOTICE.txt"
printf '%s\n' licence > "$fixture/source/licenses/OpenAL-Soft-COPYING.txt"
printf '%s\n' one > "$fixture/source/licenses/OpenAL-Soft-patches/0001-first.patch"
printf '%s\n' two > "$fixture/source/licenses/OpenAL-Soft-patches/0002-second.patch"
printf '%s\n' source > "$fixture/source/openal-soft-1.0.0.tar.bz2"
openal_files="OpenAL-Soft-NOTICE.txt licenses/OpenAL-Soft-COPYING.txt licenses/OpenAL-Soft-patches/0001-first.patch licenses/OpenAL-Soft-patches/0002-second.patch openal-soft-1.0.0.tar.bz2"
mkdir -p "$fixture/Resources/OpenAL-Soft"
printf '%s\n' stale > "$fixture/Resources/OpenAL-Soft/openal-soft-0.9.0.tar.bz2"
before=$(cd "$fixture/source" && /usr/bin/find . -type f -exec /usr/bin/shasum -a 256 {} + | /usr/bin/sort)
/bin/bash "$macos/embed-client.sh" "$fixture/source" "$fixture/destination"
[[ "$before" == "$(cd "$fixture/source" && /usr/bin/find . -type f -exec /usr/bin/shasum -a 256 {} + | /usr/bin/sort)" ]]
[[ ! -e "$fixture/destination/Info.plist" ]]
for item in bf2_client libdice_py.dylib libaidll.dylib libopenal.1.dylib; do cmp "$fixture/source/$item" "$fixture/destination/$item"; done
for file in $openal_files; do cmp "$fixture/source/$file" "$fixture/Resources/OpenAL-Soft/$file"; done
[[ ! -e "$fixture/Resources/OpenAL-Soft/openal-soft-0.9.0.tar.bz2" ]]
[[ "$(cd "$fixture/Resources/OpenAL-Soft" && /usr/bin/find . -type f | wc -l | tr -d ' ')" == 5 ]]
grep -q '  libopenal.1.dylib$' "$fixture/Resources/Setup/client-artifact.sha256"
reject() {
  if /bin/bash "$macos/embed-client.sh" "$fixture/source" "$fixture/destination" > "$fixture/rejection.log" 2>&1; then
    echo "Accepted invalid client artifact: $1" >&2; exit 1
  fi
}
mv "$fixture/source/libaidll.dylib" "$fixture/aidll"
reject 'missing library'
ln -s "$fixture/aidll" "$fixture/source/libaidll.dylib"
reject 'symlink library'
rm "$fixture/source/libaidll.dylib"
mv "$fixture/aidll" "$fixture/source/libaidll.dylib"
mv "$fixture/source/libopenal.1.dylib" "$fixture/openal"
reject 'missing OpenAL Soft library'
mv "$fixture/openal" "$fixture/source/libopenal.1.dylib"
mv "$fixture/source/licenses/OpenAL-Soft-COPYING.txt" "$fixture/copying"
reject 'missing OpenAL Soft licence'
ln -s "$fixture/copying" "$fixture/source/licenses/OpenAL-Soft-COPYING.txt"
reject 'symlink OpenAL Soft licence'
rm "$fixture/source/licenses/OpenAL-Soft-COPYING.txt"
mv "$fixture/copying" "$fixture/source/licenses/OpenAL-Soft-COPYING.txt"
mv "$fixture/source/openal-soft-1.0.0.tar.bz2" "$fixture/archive"
reject 'missing OpenAL Soft source archive'
cp "$fixture/archive" "$fixture/source/openal-soft-1.0.0.tar.bz2"
cp "$fixture/archive" "$fixture/source/openal-soft-1.0.1.tar.bz2"
reject 'two OpenAL Soft source archives'
rm "$fixture/source/openal-soft-1.0.1.tar.bz2" "$fixture/archive"
cp "$fixture/source/libopenal.1.dylib" "$fixture/openal"
/usr/bin/install_name_tool -change /usr/lib/libSystem.B.dylib /opt/homebrew/lib/libSystem.B.dylib "$fixture/source/libopenal.1.dylib" 2>/dev/null
reject 'OpenAL Soft library with a non-system dependency'
mv "$fixture/openal" "$fixture/source/libopenal.1.dylib"
cp "$fixture/source/bf2_client" "$fixture/client"
/usr/bin/lipo "$fixture/client" -thin x86_64 -output "$fixture/source/bf2_client"
reject 'single architecture'
# The developer override accepts only the host architecture, never the other one.
host=$(/usr/bin/uname -m); other=arm64; [[ "$host" == arm64 ]] && other=x86_64
/usr/bin/lipo "$fixture/client" -thin "$host" -output "$fixture/source/bf2_client"
SETUP_CLIENT_ALLOW_THIN=1 /bin/bash "$macos/embed-client.sh" "$fixture/source" "$fixture/destination" > "$fixture/thin.log" 2>&1
grep -q 'WARNING: accepting' "$fixture/thin.log"
/usr/bin/lipo "$fixture/client" -thin "$other" -output "$fixture/source/bf2_client"
if SETUP_CLIENT_ALLOW_THIN=1 /bin/bash "$macos/embed-client.sh" "$fixture/source" "$fixture/destination" > "$fixture/rejection.log" 2>&1; then
  echo 'Accepted a foreign-architecture client artifact under the developer override' >&2; exit 1
fi
cp "$fixture/client" "$fixture/source/bf2_client"
/bin/bash "$macos/embed-client.sh" "$fixture/source" "$fixture/destination" > /dev/null
cp "$fixture/client" "$fixture/source/bf2_client"
/usr/bin/install_name_tool -add_rpath /private/build-only "$fixture/source/bf2_client"
reject 'absolute build rpath'
cp "$fixture/client" "$fixture/source/bf2_client"
/usr/bin/install_name_tool -change @rpath/libdice_py.dylib /private/build-only/libdice_py.dylib "$fixture/source/bf2_client"
reject 'absolute build dependency'
cp "$fixture/client" "$fixture/source/bf2_client"
# Exercise staging and signing with all four fixtures, never hdiutil.
app="$fixture/OpenBF2.app"
mkdir -p "$app/Contents/MacOS"
cp "$fixture/source/"{bf2_client,libdice_py.dylib,libaidll.dylib,libopenal.1.dylib} "$app/Contents/MacOS/"
cp "$fixture/source/bf2_client" "$app/Contents/MacOS/OpenBF2"
cp "$macos/Info.plist" "$app/Contents/Info.plist"
SETUP_SIGN_IDENTITY=- /bin/bash "$macos/build-dmg.sh" "$app" "$fixture/test.dmg" --check-only
[[ ! -e "$fixture/test.dmg" ]]
echo 'Client import: universal copy, read-only source, restricted files, OpenAL Soft library and licence material (stale files replaced), missing/symlink/single-arch/rpath/dependency/source-archive rejection, host-only developer override; nested signing passed.'
