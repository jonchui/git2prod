#!/usr/bin/env bash
set -euo pipefail

REPO_URL="https://github.com/jonchui/git2prod.git"
TMP_DIR="$(mktemp -d)"

cleanup() {
  rm -rf "$TMP_DIR" || true
}
trap cleanup EXIT

if ! command -v git >/dev/null 2>&1; then
  echo "git is required to run git2prod installer." >&2
  exit 1
fi

git clone --depth 1 "$REPO_URL" "$TMP_DIR/git2prod" >/dev/null 2>&1

bash "$TMP_DIR/git2prod/git2prod.sh" "$@"
