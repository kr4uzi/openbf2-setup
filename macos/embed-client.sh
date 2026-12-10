#!/bin/bash
# Read-only source artifact. Only these four native files and the OpenAL Soft licence material may enter
# the bundle (docs/client-artifact.md).
set -euo pipefail
[[ $# == 2 ]] || { echo 'Usage: embed-client.sh SOURCE_DIRECTORY BUNDLE_MACOS_DIRECTORY' >&2; exit 2; }
source_dir=$1
destination=$2
fail() { echo "$*" >&2; exit 1; }
[[ -d "$source_dir" && ! -L "$source_dir" && -d "$destination" && ! -L "$destination" ]] || fail 'Expected real source and destination directories'
[[ "$(cd "$source_dir" && pwd -P)" != "$(cd "$destination" && pwd -P)" ]] || fail 'Source and destination must differ'
# Release imports must be universal. SETUP_CLIENT_ALLOW_THIN=1 is a developer
# override for an engine build of the host architecture only; build-dmg.sh still
# rejects such a bundle, so it can never reach a disk image.
natives=(bf2_client libdice_py.dylib libaidll.dylib libopenal.1.dylib)
required_archs='arm64 x86_64'
if [[ "${SETUP_CLIENT_ALLOW_THIN:-}" == 1 ]]; then
  required_archs=$(/usr/bin/uname -m)
  echo "WARNING: accepting a $required_archs-only client artifact (developer build, not distributable)" >&2
fi
for item in "${natives[@]}"; do
  binary="$source_dir/$item"
  [[ -f "$binary" && ! -L "$binary" ]] || fail "Missing regular native artifact: $item"
  kind=$(/usr/bin/file -b "$binary")
  if [[ "$item" == bf2_client ]]; then
    [[ "$kind" == *Mach-O*executable* && -x "$binary" ]] || fail "Expected executable Mach-O: $item"
  else
    [[ "$kind" == *Mach-O*dynamically\ linked\ shared\ library* ]] || fail "Expected native dylib: $item"
  fi
  # shellcheck disable=SC2086
  /usr/bin/lipo "$binary" -verify_arch $required_archs || fail "Expected architectures ($required_archs): $item"
  for arch in $required_archs; do
    while IFS= read -r dependency; do
      case "$dependency" in
        /usr/lib/*|/System/Library/*|@rpath/libdice_py.dylib|@loader_path/libdice_py.dylib|@executable_path/libdice_py.dylib|@rpath/libaidll.dylib|@loader_path/libaidll.dylib|@executable_path/libaidll.dylib|@rpath/libopenal.1.dylib) ;;
        *) fail "Unsupported dependency in $item ($arch): $dependency" ;;
      esac
    done < <(/usr/bin/otool -arch "$arch" -L "$binary" | /usr/bin/awk '/^[[:space:]]/ {sub(/^[[:space:]]+/, ""); sub(/ \(compatibility.*/, ""); print}')
    paths=$(/usr/bin/otool -arch "$arch" -l "$binary" | /usr/bin/awk '$1 == "cmd" && $2 == "LC_RPATH" {getline; getline; sub(/^ *path /, ""); sub(/ \(offset.*/, ""); print}')
    while IFS= read -r rpath; do
      [[ -z "$rpath" || "$rpath" == '@loader_path' || "$rpath" == '@executable_path' ]] || fail "Unsupported rpath in $item ($arch): $rpath"
    done <<< "$paths"
    if [[ "$item" == bf2_client ]]; then
      [[ "$paths" == *'@loader_path'* || "$paths" == *'@executable_path'* ]] || fail "Missing sibling-library rpath in $item ($arch)"
    fi
  done
  [[ ! -L "$destination/$item" ]] || fail "Symlink destination: $item"
done
# OpenAL Soft is LGPL: its notice, licence, the patches applied and the exact source travel with the library,
# under Resources/OpenAL-Soft with the client folder's relative paths. bf2_client loads the library at run time.
licences=(OpenAL-Soft-NOTICE.txt licenses/OpenAL-Soft-COPYING.txt)
shopt -s nullglob
patches=("$source_dir"/licenses/OpenAL-Soft-patches/*.patch)
sources=("$source_dir"/openal-soft-*.tar.bz2)
shopt -u nullglob
[[ ${#sources[@]} == 1 ]] || fail "Expected exactly one OpenAL Soft source archive (openal-soft-<version>.tar.bz2), found ${#sources[@]}"
for file in "${patches[@]}" "${sources[@]}"; do licences+=("${file#"$source_dir/"}"); done
for file in "${licences[@]}"; do
  [[ -f "$source_dir/$file" && ! -L "$source_dir/$file" ]] || fail "Missing regular OpenAL Soft licence file: $file"
done
openal="$destination/../Resources/OpenAL-Soft"
[[ ! -L "$openal" ]] || fail 'Symlink destination: Resources/OpenAL-Soft'
for item in "${natives[@]}"; do
  /bin/cp "$source_dir/$item" "$destination/$item"
done
# replaced as a whole, so files of an earlier client (an older source archive) do not stay behind
/bin/rm -rf "$openal"
for file in "${licences[@]}"; do
  /bin/mkdir -p "$(dirname "$openal/$file")"
  /bin/cp "$source_dir/$file" "$openal/$file"
done
# What was embedded, by content: the build signs the copies afterwards, which rewrites their bytes, so a
# release check compares the artifact against this record (sealed with the bundle) instead of the files.
record="$destination/../Resources/Setup/client-artifact.sha256"
/bin/mkdir -p "$(dirname "$record")"
(cd "$source_dir" && /usr/bin/shasum -a 256 "${natives[@]}") > "$record"
echo "Embedded ${natives[*]} ($required_archs; source unchanged) and the OpenAL Soft licence material."
