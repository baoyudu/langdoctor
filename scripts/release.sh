#!/bin/bash
# Builds a universal release zip and the Homebrew cask for it.
#
#   scripts/release.sh 0.2.0            build only: build/LangDoctor-0.2.0.zip + build/langdoctor.rb
#   scripts/release.sh 0.2.0 --publish  also tag, create the GitHub release, and update the tap
#
# RELEASE_REPO  where the zip is uploaded (default baoyudu/langdoctor; must be public for brew)
# TAP_REPO      Homebrew tap that gets Casks/langdoctor.rb (default baoyudu/homebrew-tap)
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION="${1:?usage: scripts/release.sh <version> [--publish]}"
PUBLISH="${2:-}"
RELEASE_REPO="${RELEASE_REPO:-baoyudu/langdoctor}"
TAP_REPO="${TAP_REPO:-baoyudu/homebrew-tap}"
TAG="v$VERSION"
ZIP="build/LangDoctor-$VERSION.zip"
URL="https://github.com/$RELEASE_REPO/releases/download/$TAG/LangDoctor-$VERSION.zip"

if [ "$PUBLISH" = "--publish" ]; then
  [ -z "$(git status --porcelain)" ] || { echo "Working tree is not clean; commit first." >&2; exit 1; }
  ! git rev-parse -q --verify "refs/tags/$TAG" >/dev/null || { echo "Tag $TAG already exists." >&2; exit 1; }
fi

scripts/build-app.sh --universal --version "$VERSION"
rm -f "$ZIP"
# ditto keeps the bundle's signature and extended attributes intact (plain zip can break them).
ditto -c -k --keepParent build/LangDoctor.app "$ZIP"
SHA=$(shasum -a 256 "$ZIP" | awk '{print $1}')

sed -e "s|__VERSION__|$VERSION|" -e "s|__SHA256__|$SHA|" \
    -e "s|__URL__|https://github.com/$RELEASE_REPO/releases/download/v#{version}/LangDoctor-#{version}.zip|" \
    packaging/langdoctor.rb.template > build/langdoctor.rb
echo "Built $ZIP"
echo "  sha256 $SHA"
echo "  cask   build/langdoctor.rb"

[ "$PUBLISH" = "--publish" ] || exit 0

git tag "$TAG"
git push origin "$TAG"
gh release create "$TAG" "$ZIP" --repo "$RELEASE_REPO" --title "LangDoctor $VERSION" --generate-notes

tap_dir=$(mktemp -d)
gh repo clone "$TAP_REPO" "$tap_dir" -- --depth 1
mkdir -p "$tap_dir/Casks"
cp build/langdoctor.rb "$tap_dir/Casks/langdoctor.rb"
git -C "$tap_dir" add Casks/langdoctor.rb
git -C "$tap_dir" commit -m "langdoctor $VERSION"
git -C "$tap_dir" push
rm -rf "$tap_dir"
echo "Published: brew install --cask ${TAP_REPO%%/homebrew-*}/${TAP_REPO#*/homebrew-}/langdoctor"
