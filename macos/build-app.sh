#!/bin/sh
set -eu

macos_dir=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
project_dir=$(dirname "$macos_dir")
cd "$project_dir"

if [ "$(uname -m)" != arm64 ]; then
    printf '%s\n' "This build targets Apple silicon. Run it on an Apple silicon Mac." >&2
    exit 1
fi

temp_dir=${TMPDIR:-/tmp}
build_root=$(mktemp -d "${temp_dir%/}/bea-build.XXXXXXXX")
app="$build_root/Bea.app"
output="$project_dir/Bea.app"
previous="$build_root/previous-Bea.app"

cleanup() {
    if [ -d "$previous" ] && [ ! -e "$output" ]; then
        mv "$previous" "$output" || return
    fi
    rm -rf "$build_root"
}
trap cleanup EXIT
trap 'exit 1' HUP INT TERM

mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$macos_dir/Info.plist" "$app/Contents/Info.plist"

swiftc -O -target arm64-apple-macos13 \
    "$macos_dir/App.swift" "$macos_dir/LiveLocationView.swift" \
    "$macos_dir/UCRTrackingView.swift" "$macos_dir/LiveCampusPlaces.swift" \
    -o "$app/Contents/MacOS/Bea"

swiftc -O -parse-as-library -target arm64-apple-macos13 "$macos_dir/MakeIcon.swift" -o "$build_root/make-icon"
"$build_root/make-icon" "$project_dir/bea/static/bea.svg" "$build_root/bea.png"

iconset="$build_root/Bea.iconset"
mkdir "$iconset"
for size in 16 32 128 256 512; do
    sips -z "$size" "$size" "$build_root/bea.png" --out "$iconset/icon_${size}x${size}.png" >/dev/null
    double=$((size * 2))
    sips -z "$double" "$double" "$build_root/bea.png" --out "$iconset/icon_${size}x${size}@2x.png" >/dev/null
done
iconutil -c icns "$iconset" -o "$app/Contents/Resources/Bea.icns"

python3 -m venv "$build_root/venv"
python="$build_root/venv/bin/python"
"$python" -m pip install --disable-pip-version-check -q -r requirements.txt 'PyInstaller==6.16.0'
"$python" -m PyInstaller --noconfirm --onedir --target-architecture arm64 \
    --name bea-server --paths "$project_dir" \
    --add-data "$project_dir/bea/templates:bea/templates" \
    --add-data "$project_dir/bea/static:bea/static" \
    --workpath "$build_root/work" --distpath "$app/Contents/Resources" \
    --specpath "$build_root" "$macos_dir/serve_demo.py"

plutil -lint "$app/Contents/Info.plist"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"

if [ -e "$output" ]; then
    if ! [ -d "$output" ] || [ -L "$output" ] || \
        [ "$(/usr/libexec/PlistBuddy -c 'Print CFBundleIdentifier' "$output/Contents/Info.plist" 2>/dev/null)" != com.bea.walk.demo ]; then
        printf '%s\n' "An unrelated Bea.app occupies the output path. Move it before rebuilding." >&2
        exit 1
    fi
    mv "$output" "$previous"
fi
mv "$app" "$output"

# Finder may attach metadata on the Desktop while signing checks run.
# Verify the delivered bundle's signed contents through a clean copy.
verified="$build_root/verified/Bea.app"
if ! ditto --norsrc --noextattr "$output" "$verified" ||
    ! codesign --verify --deep --strict "$verified"; then
    mv "$output" "$app"
    exit 1
fi

printf 'Built %s\n' "$output"
