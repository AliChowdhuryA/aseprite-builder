#!/usr/bin/env bash
set -euo pipefail

if [[ "$(id -u)" -eq 0 ]]; then
  echo "ERROR: Run as a non-root user (makepkg refuses to run as root)." >&2
  exit 1
fi

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "$SCRIPT_DIR/.." && pwd)"

ASEPRITE_REF="${ASEPRITE_REF:-latest}"
SKIA_URL_OVERRIDE="${SKIA_URL_OVERRIDE:-}"
OUT_DIR="${OUT_DIR:-$PWD/dist}"
WORK_DIR="${WORK_DIR:-$PWD/.work/cachyos}"

for cmd in git curl jq unzip makepkg cmake ninja clang clang++; do
  if ! command -v "$cmd" >/dev/null 2>&1; then
    echo "ERROR: Required command '$cmd' not found in PATH." >&2
    exit 1
  fi
done

if [[ "$ASEPRITE_REF" == "latest" ]]; then
  echo "Resolving latest Aseprite release tag..."
  curl_args=(-fsSL -H "Accept: application/vnd.github+json")
  if [[ -n "${GITHUB_TOKEN:-}" ]]; then
    curl_args+=(-H "Authorization: Bearer $GITHUB_TOKEN")
  fi
  ASEPRITE_REF="$(curl "${curl_args[@]}" "https://api.github.com/repos/aseprite/aseprite/releases/latest" | jq -r '.tag_name')"
  if [[ -z "$ASEPRITE_REF" || "$ASEPRITE_REF" == "null" ]]; then
    echo "ERROR: Failed to resolve latest Aseprite release tag from GitHub API." >&2
    exit 1
  fi
fi

echo "Building Aseprite ref: $ASEPRITE_REF"

rm -rf "$WORK_DIR"
mkdir -p "$WORK_DIR" "$OUT_DIR"
OUT_DIR="$(cd "$OUT_DIR" && pwd)"
WORK_DIR="$(cd "$WORK_DIR" && pwd)"

SRC_DIR="$WORK_DIR/aseprite-src"
SKIA_DIR="$WORK_DIR/skia"
PKG_WORK_DIR="$WORK_DIR/pkg"

echo "Cloning aseprite ($ASEPRITE_REF)..."
if ! git clone --depth 1 --branch "$ASEPRITE_REF" https://github.com/aseprite/aseprite.git "$SRC_DIR" 2>/dev/null; then
  rm -rf "$SRC_DIR"
  git clone https://github.com/aseprite/aseprite.git "$SRC_DIR"
  git -C "$SRC_DIR" checkout "$ASEPRITE_REF"
fi
git -C "$SRC_DIR" submodule update --init --recursive

if [[ "$ASEPRITE_REF" =~ ^v?[0-9]+(\.[0-9]+)+ ]]; then
  RAW_VER="${ASEPRITE_REF#v}"
  RAW_VER="${RAW_VER//-/.}"
else
  RAW_VER="$(git -C "$SRC_DIR" describe --tags --long --always 2>/dev/null || true)"
  if [[ -z "$RAW_VER" ]]; then
    RAW_VER="$(date +%Y.%m.%d).$(git -C "$SRC_DIR" rev-parse --short HEAD)"
  fi
fi
PKGVER="$(printf '%s' "$RAW_VER" | sed -E 's/^v//; s/[^0-9A-Za-z._]/./g; s/\.+/./g; s/^\.//; s/\.$//')"
if [[ -z "$PKGVER" ]]; then
  PKGVER="1.3.0"
fi
echo "Computed Arch pkgver: $PKGVER"

if [[ -n "$SKIA_URL_OVERRIDE" ]]; then
  SKIA_URL="$SKIA_URL_OVERRIDE"
else
  SKIA_URL="$(bash "$SRC_DIR/laf/misc/skia-url.sh" release linux x64)"
fi
echo "Downloading Skia from: $SKIA_URL"

mkdir -p "$SKIA_DIR"
curl -fsSL -o "$WORK_DIR/skia.zip" "$SKIA_URL"
unzip -q -o "$WORK_DIR/skia.zip" -d "$SKIA_DIR"

mkdir -p "$PKG_WORK_DIR"
cp "$REPO_ROOT/packaging/arch/PKGBUILD" "$PKG_WORK_DIR/PKGBUILD"
sed -i -E "s/^pkgver=.*/pkgver=${PKGVER}/" "$PKG_WORK_DIR/PKGBUILD"

echo "Running makepkg..."
(
  cd "$PKG_WORK_DIR"
  ASEPRITE_SRC_DIR="$SRC_DIR" \
  ASEPRITE_SKIA_DIR="$SKIA_DIR" \
  makepkg --force --cleanbuild
)

shopt -s nullglob
pkgs=("$PKG_WORK_DIR"/aseprite-*.pkg.tar.zst)
if [[ ${#pkgs[@]} -eq 0 ]]; then
  echo "ERROR: No .pkg.tar.zst produced by makepkg." >&2
  exit 1
fi

for pkg in "${pkgs[@]}"; do
  cp -f "$pkg" "$OUT_DIR/"
done

(
  cd "$OUT_DIR"
  sha256sum aseprite-*.pkg.tar.zst > SHA256SUMS.txt
)

echo "Build complete. Artifacts in $OUT_DIR:"
ls -lh "$OUT_DIR"
