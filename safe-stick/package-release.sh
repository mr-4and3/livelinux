#!/usr/bin/env bash

set -euo pipefail

output_dir=${1:?Usage: package-release.sh <output-directory>}
repo_root=$(git rev-parse --show-toplevel)
version=$(sed -n 's/^version = "\([^"]*\)"/\1/p' "$repo_root/safe-stick/Cargo.toml")

if [[ -z "$version" ]]; then
    echo "Could not read the Safe Stick version from safe-stick/Cargo.toml." >&2
    exit 1
fi

mkdir -p "$output_dir"
app_dir=$(mktemp -d)
bundle_dir=$(mktemp -d)
trap 'rm -rf "$app_dir" "$bundle_dir"' EXIT

export CARGO_TARGET_DIR=${CARGO_TARGET_DIR:-/tmp/safe-stick-target}
cargo build --manifest-path "$repo_root/safe-stick/Cargo.toml" --release --locked
binary="$CARGO_TARGET_DIR/release/safe-stick"

mkdir -p \
    "$app_dir/usr/bin" \
    "$app_dir/usr/share/applications" \
    "$app_dir/usr/share/icons/hicolor/scalable/apps" \
    "$app_dir/usr/share/icons/hicolor/256x256/apps" \
    "$app_dir/usr/share/doc/safe-stick"
chmod 0755 "$app_dir"
install -m 0755 "$binary" "$app_dir/usr/bin/safe-stick"
install -m 0644 "$repo_root/safe-stick/safe-stick.desktop" \
    "$app_dir/usr/share/applications/safe-stick.desktop"
install -m 0644 "$repo_root/safe-stick/safe-stick.svg" \
    "$app_dir/usr/share/icons/hicolor/scalable/apps/safe-stick.svg"
rsvg-convert --width 256 --height 256 \
    "$repo_root/safe-stick/safe-stick.svg" \
    > "$app_dir/usr/share/icons/hicolor/256x256/apps/safe-stick.png"
install -m 0644 "$app_dir/usr/share/icons/hicolor/256x256/apps/safe-stick.png" \
    "$app_dir/safe-stick.png"
install -m 0644 "$repo_root/README.md" "$repo_root/License.txt" \
    "$app_dir/usr/share/doc/safe-stick/"

mkdir -p "$bundle_dir/safe-stick"
install -m 0755 "$binary" "$bundle_dir/safe-stick/safe-stick"
cp "$repo_root/README.md" "$repo_root/License.txt" "$bundle_dir/safe-stick/"
git -C "$repo_root" ls-files -z -- scripts |
    tar --null -T - -cf - |
    tar -xf - -C "$bundle_dir/safe-stick"
tar -czf "$output_dir/safe-stick-$version.tar.gz" -C "$bundle_dir" safe-stick

(
    cd "$output_dir"
    ARCH=x86_64 \
        LDAI_NO_APPSTREAM=1 \
        LDAI_OUTPUT="safe-stick-$version-x86_64.AppImage" \
        APPIMAGE_EXTRACT_AND_RUN=1 \
        /opt/linuxdeploy-x86_64.AppImage \
        --appdir "$app_dir" \
        --executable "$app_dir/usr/bin/safe-stick" \
        --desktop-file "$app_dir/usr/share/applications/safe-stick.desktop" \
        --icon-file "$app_dir/usr/share/icons/hicolor/256x256/apps/safe-stick.png" \
        --output appimage
)
