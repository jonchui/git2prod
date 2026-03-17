#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

# Current default version
DEFAULT_VERSION="v1"

if [[ "${1:-}" == "--version" ]]; then
  echo "git2prod ${DEFAULT_VERSION}"
  exit 0
fi

bash "$SCRIPT_DIR/scripts/${DEFAULT_VERSION}/init_vercel_github_baseline.sh" "$@"
