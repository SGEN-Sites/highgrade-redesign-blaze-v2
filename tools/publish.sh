#!/usr/bin/env bash
# publish.sh - export the committed workspace to the public repo (main) and the noindex Pages preview (gh-pages).
#   KEYS_DIR=<folder outside the project holding fal.key> bash tools/publish.sh "<commit message>"
# The Higgsfield key is scanned from the HF_KEY environment variable (no key file). Never pushes the workspace repo
# itself. Every gate runs BEFORE anything is pushed: build, link check (fails on a broken link), preview build (fails
# on an unprefixed reference), secret scan and residue scan of BOTH public copies (all fail closed).
set -euo pipefail
cd "$(dirname "$0")/.."
# V2 (7 Dec 2026): this source publishes to its own repo and link. V1 keeps SGEN-Sites/highgrade-redesign-blaze and
# its local clones publish/repo and preview/; V2's clones are separate, so publishing V2 can never write to V1.
REPO_URL="https://github.com/SGEN-Sites/highgrade-redesign-blaze-v2.git"
PREFIX="/highgrade-redesign-blaze-v2"
SRC_DIR="publish/v2-repo"
PAGES_DIR="publish/v2-pages"
KEYS="${KEYS_DIR:?set KEYS_DIR to the folder holding fal.key (outside the project)}"
[ -n "${HF_KEY:-}" ] || { echo "HF_KEY is not set: cannot scan for the Higgsfield key"; exit 1; }
SCAN=(--keys "$KEYS/fal.key" --env-key HF_KEY)
# neither public copy may name the site whose architecture was adopted, nor an earlier client; the list stays in tmp/
RESIDUE=(--patterns tmp/residue.json)
MSG="${1:-Update}"
GIT_NAME="$(git log -1 --format=%an)"; GIT_EMAIL="$(git log -1 --format=%ae)"
TRAILER=$'\n\nCo-Authored-By: Claude Opus 5.5 <noreply@anthropic.com>'

[ -z "$(git status --porcelain)" ] || { echo "workspace not clean: commit first"; exit 1; }

# ---- 1. build + link check (gate) ----
MSYS_NO_PATHCONV=1 node src/build.mjs
node tools/link-check.mjs --dir dist > tmp/link-check.log 2>&1 || { tail -30 tmp/link-check.log; echo "link check failed"; exit 1; }
grep -E "^files|broken" tmp/link-check.log | head -3 || true

# ---- 2. both public copies, built and scanned before any push ----
mkdir -p "$SRC_DIR" "$PAGES_DIR"
if [ ! -d "$SRC_DIR/.git" ]; then git -C "$SRC_DIR" init -q -b main; git -C "$SRC_DIR" remote add origin "$REPO_URL"; fi
if [ ! -d "$PAGES_DIR/.git" ]; then git -C "$PAGES_DIR" init -q -b gh-pages; git -C "$PAGES_DIR" remote add origin "$REPO_URL"; fi
for d in "$SRC_DIR" "$PAGES_DIR"; do # never push from a clone of another repo
  [ "$(git -C "$d" remote get-url origin)" = "$REPO_URL" ] || { echo "$d is a clone of $(git -C "$d" remote get-url origin), not $REPO_URL"; exit 1; }
done
find "$SRC_DIR" -mindepth 1 -maxdepth 1 ! -name .git -exec rm -rf {} +
git archive HEAD | tar -x -C "$SRC_DIR"
MSYS_NO_PATHCONV=1 node tools/make-pages-preview.mjs --prefix "$PREFIX" --out "$PAGES_DIR"
for d in "$SRC_DIR" "$PAGES_DIR"; do
  node tools/secret-scan.mjs --dir "$d" "${SCAN[@]}"
  node tools/residue-scan.mjs --dir "$d" "${RESIDUE[@]}"
done

# ---- 3. push ----
git -C "$SRC_DIR" add -A
git -C "$SRC_DIR" -c user.name="$GIT_NAME" -c user.email="$GIT_EMAIL" commit -q -m "$MSG$TRAILER" || echo "repo: nothing to commit"
git -C "$SRC_DIR" push -q -u origin main
git -C "$PAGES_DIR" add -A
git -C "$PAGES_DIR" -c user.name="$GIT_NAME" -c user.email="$GIT_EMAIL" commit -q -m "Preview: $MSG$TRAILER" || echo "preview: nothing to commit"
git -C "$PAGES_DIR" push -q -u origin gh-pages
echo "published: repo $(git -C "$SRC_DIR" rev-parse --short HEAD), preview $(git -C "$PAGES_DIR" rev-parse --short HEAD)"
