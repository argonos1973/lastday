#!/bin/bash
# Rebuilds the .23 downloads page (ES + EN):
#   - substitutes @VERSION@ with the current short HEAD hash
#   - preserves the public language routing: English at index.html, Spanish at
#     index_es.html, with index_en.html redirecting to the English root
#
# The page shows no per-version revision history: it is a player-facing
# landing, not a developer changelog. tools/web/changelog_es.txt /
# changelog_en.txt remain the project's own record of notable changes.
#
# Usage: tools/web/update_index.sh
#   tools/web/index.html / index_en.html are the tracked TEMPLATES
#   (they keep @PLACEHOLDERS@); rendered pages go to build/dist/.
#   VERSION_OVERRIDE=<hash> overrides the badge (published binaries' hash).
set -euo pipefail
cd "$(dirname "$0")/../.."

# VERSION_OVERRIDE lets the page badge name the version of the published
# binaries even when HEAD already has newer non-exported commits.
VERSION="${VERSION_OVERRIDE:-$(git rev-parse --short HEAD)}"
mkdir -p build/tmp build/dist

render() {
	# $1 = template, $2 = output
	sed -e "s/@VERSION@/$VERSION/g" "$1" > "$2.tmp"
	mv "$2.tmp" "$2"
	echo "$(basename "$2") regenerated (v$VERSION)"
}

render "tools/web/index_en.html" "build/dist/index.html"
render "tools/web/index.html"    "build/dist/index_es.html"
cat > build/dist/index_en.html <<'EOF'
<!DOCTYPE html><html><head><meta charset="utf-8"><meta http-equiv="refresh" content="0; url=index.html"><title>Last Day — Play online</title></head><body><p><a href="index.html">Continue to Last Day</a></p></body></html>
EOF
echo "index_en.html redirect regenerated"
