#!/bin/bash
set -euo pipefail
if (( $# != 2 )); then
    printf 'Usage: bash %s path/to/Rs500.exe "/path/RSLogix Micro.app"\n' "$0" >&2
    exit 2
fi
source_dir="$(cd "${0%/*}" && pwd -P)"
case "$2" in *.app) ;; *) printf 'La destination doit se terminer par .app.\n' >&2; exit 2 ;; esac
[[ ! -e "$2" ]] || { printf 'La destination existe déjà.\n' >&2; exit 1; }
scratch="$(mktemp -d)"
trap 'rm -rf -- "$scratch"' EXIT
bundle="$scratch/RSLogix Micro.app"
mkdir -p "$bundle/Contents/MacOS" "$bundle/Contents/Resources"
cp "$source_dir/Info.plist" "$bundle/Contents/Info.plist"
python3 "$source_dir/extract_icon.py" "$1" "$scratch/RSLogix.ico"
/usr/bin/sips -s format icns "$scratch/RSLogix.ico" --out "$bundle/Contents/Resources/RSLogix.icns" >/dev/null
xcrun swiftc -parse-as-library -swift-version 5 -O -target arm64-apple-macos13.0 -module-cache-path "$scratch/modules" \
  "$source_dir/main.swift" -o "$bundle/Contents/MacOS/RSLogixMicro"
codesign --force --sign - --timestamp=none "$bundle"
codesign --verify --strict "$bundle"
ditto --norsrc "$bundle" "$2"
file "$2/Contents/MacOS/RSLogixMicro"
