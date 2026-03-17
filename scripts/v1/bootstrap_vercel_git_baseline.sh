#!/usr/bin/env bash
set -euo pipefail

# Bootstrap a Vercel + GitHub baseline into any repo:
# - Adds a CI quality-gate workflow (checks only, no deploy jobs)
# - Optionally applies GitHub branch protection requiring that check

ROOT_DIR="."
APP_DIR=""
WORKFLOW_FILE=".github/workflows/quality-gate.yml"
WORKFLOW_NAME="Quality Gate"
CHECK_NAME="quality-gate"
INSTALL_CMD=""
TEST_CMD=""
LINT_CMD=""
BUILD_CMD=""
APPLY_BRANCH_PROTECTION="false"
REPO_SLUG=""
REQUIRED_CHECKS=()

usage() {
  cat <<'EOF'
Usage:
  bootstrap_vercel_git_baseline.sh --app-dir <path> [options]

Required:
  --app-dir <path>            App directory to watch/run commands in (e.g. backend)

At least one command required:
  --install "<cmd>"           Install command
  --test "<cmd>"              Test command
  --lint "<cmd>"              Lint command
  --build "<cmd>"             Build command

Optional:
  --root-dir <path>           Repo root (default: .)
  --workflow-file <path>      Workflow output path (default: .github/workflows/quality-gate.yml)
  --workflow-name <name>      Workflow display name (default: Quality Gate)
  --check-name <name>         Job/check name required by branch protection (default: quality-gate)
  --repo <owner/name>         GitHub repo slug (auto-detected from `gh` if omitted)
  --require-check <name>      Add an extra required status check (repeatable)
  --apply-branch-protection   Apply required check to main using GitHub API
  -h, --help                  Show this help

Notes:
  - This sets up "checks only" in GitHub Actions.
  - Deployments are expected to be handled by native Vercel Git integration.
EOF
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --root-dir) ROOT_DIR="$2"; shift 2 ;;
    --app-dir) APP_DIR="$2"; shift 2 ;;
    --workflow-file) WORKFLOW_FILE="$2"; shift 2 ;;
    --workflow-name) WORKFLOW_NAME="$2"; shift 2 ;;
    --check-name) CHECK_NAME="$2"; shift 2 ;;
    --install) INSTALL_CMD="$2"; shift 2 ;;
    --test) TEST_CMD="$2"; shift 2 ;;
    --lint) LINT_CMD="$2"; shift 2 ;;
    --build) BUILD_CMD="$2"; shift 2 ;;
    --repo) REPO_SLUG="$2"; shift 2 ;;
    --require-check) REQUIRED_CHECKS+=("$2"); shift 2 ;;
    --apply-branch-protection) APPLY_BRANCH_PROTECTION="true"; shift 1 ;;
    -h|--help) usage; exit 0 ;;
    *)
      echo "Unknown argument: $1" >&2
      usage
      exit 1
      ;;
  esac
done

if [[ -z "$APP_DIR" ]]; then
  echo "--app-dir is required" >&2
  usage
  exit 1
fi

REQUIRED_CHECKS+=("$CHECK_NAME")

if [[ -z "$INSTALL_CMD" && -z "$TEST_CMD" && -z "$LINT_CMD" && -z "$BUILD_CMD" ]]; then
  echo "Provide at least one of --install/--test/--lint/--build" >&2
  usage
  exit 1
fi

if [[ ! -d "$ROOT_DIR" ]]; then
  echo "root-dir does not exist: $ROOT_DIR" >&2
  exit 1
fi

if [[ ! -d "$ROOT_DIR/$APP_DIR" ]]; then
  echo "app-dir does not exist: $ROOT_DIR/$APP_DIR" >&2
  exit 1
fi

mkdir -p "$ROOT_DIR/$(dirname "$WORKFLOW_FILE")"

{
  echo "name: $WORKFLOW_NAME"
  echo
  echo "on:"
  echo "  push:"
  echo "    branches: [\"main\"]"
  echo "    paths:"
  echo "      - \"$APP_DIR/**\""
  echo "      - \"$WORKFLOW_FILE\""
  echo "  pull_request:"
  echo "    paths:"
  echo "      - \"$APP_DIR/**\""
  echo "      - \"$WORKFLOW_FILE\""
  echo
  echo "concurrency:"
  echo "  group: $CHECK_NAME-\${{ github.ref }}"
  echo "  cancel-in-progress: true"
  echo
  echo "jobs:"
  echo "  $CHECK_NAME:"
  echo "    name: $CHECK_NAME"
  echo "    runs-on: ubuntu-latest"
  echo
  echo "    defaults:"
  echo "      run:"
  echo "        working-directory: $APP_DIR"
  echo
  echo "    steps:"
  echo "      - uses: actions/checkout@v4"

  if [[ -f "$ROOT_DIR/$APP_DIR/package.json" ]]; then
    echo
    echo "      - name: Set up Node.js"
    echo "        uses: actions/setup-node@v4"
    echo "        with:"
    echo "          node-version: \"20\""
    if [[ -f "$ROOT_DIR/$APP_DIR/package-lock.json" ]]; then
      echo "          cache: \"npm\""
      echo "          cache-dependency-path: $APP_DIR/package-lock.json"
    fi
  fi

  if [[ -f "$ROOT_DIR/$APP_DIR/requirements.txt" ]]; then
    echo
    echo "      - name: Set up Python"
    echo "        uses: actions/setup-python@v5"
    echo "        with:"
    echo "          python-version: \"3.11\""
    echo "          cache: \"pip\""
    echo "          cache-dependency-path: $APP_DIR/requirements.txt"
  fi

  if [[ -n "$INSTALL_CMD" ]]; then
    echo
    echo "      - name: Install dependencies"
    echo "        run: $INSTALL_CMD"
  fi
  if [[ -n "$LINT_CMD" ]]; then
    echo
    echo "      - name: Lint"
    echo "        run: $LINT_CMD"
  fi
  if [[ -n "$TEST_CMD" ]]; then
    echo
    echo "      - name: Test"
    echo "        run: $TEST_CMD"
  fi
  if [[ -n "$BUILD_CMD" ]]; then
    echo
    echo "      - name: Build"
    echo "        run: $BUILD_CMD"
  fi
} > "$ROOT_DIR/$WORKFLOW_FILE"

echo "Wrote workflow: $ROOT_DIR/$WORKFLOW_FILE"

if [[ "$APPLY_BRANCH_PROTECTION" == "true" ]]; then
  if ! command -v gh >/dev/null 2>&1; then
    echo "gh CLI is required for --apply-branch-protection" >&2
    exit 1
  fi

  if [[ -z "$REPO_SLUG" ]]; then
    REPO_SLUG="$(gh repo view --json nameWithOwner --jq .nameWithOwner)"
  fi

  echo "Applying branch protection on $REPO_SLUG (main)..."

  UNIQUE_CHECKS=()
  for check in "${REQUIRED_CHECKS[@]}"; do
    seen="false"
    if [[ ${#UNIQUE_CHECKS[@]} -gt 0 ]]; then
      for existing in "${UNIQUE_CHECKS[@]}"; do
        if [[ "$existing" == "$check" ]]; then
          seen="true"
          break
        fi
      done
    fi
    if [[ "$seen" == "false" ]]; then
      UNIQUE_CHECKS+=("$check")
    fi
  done

  CONTEXTS_JSON=""
  for check in "${UNIQUE_CHECKS[@]}"; do
    if [[ -n "$CONTEXTS_JSON" ]]; then
      CONTEXTS_JSON+=", "
    fi
    CONTEXTS_JSON+="\"$check\""
  done

  if gh api \
    --method PUT \
    -H "Accept: application/vnd.github+json" \
    "repos/$REPO_SLUG/branches/main/protection" \
    --input - <<EOF
{
  "required_status_checks": {
    "strict": true,
    "contexts": [$CONTEXTS_JSON]
  },
  "enforce_admins": false,
  "required_pull_request_reviews": null,
  "restrictions": null,
  "required_linear_history": false,
  "allow_force_pushes": false,
  "allow_deletions": false,
  "block_creations": false,
  "required_conversation_resolution": true,
  "lock_branch": false,
  "allow_fork_syncing": true
}
EOF
  then
    echo "Branch protection updated. Required checks: ${UNIQUE_CHECKS[*]}"
  else
    echo "Warning: Could not apply branch protection (e.g. private repo on free plan). Configure manually in GitHub Settings > Branches."
  fi
fi

cat <<EOF

Next steps:
1) In Vercel, import this repo and set Production Branch = main.
2) Ensure Vercel env vars are set for production/preview.
3) Open a PR and verify:
   - GitHub check '$CHECK_NAME' passes
   - Vercel creates a Preview deployment
4) Merge to main and verify Vercel Production deployment.
EOF
