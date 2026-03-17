#!/usr/bin/env bash
set -euo pipefail

APP_DIR=""
INSTALL_CMD=""
TEST_CMD=""
LINT_CMD=""
BUILD_CMD=""
LINK_VERCEL="false"
ADD_README="false"
APPLY_BP="false"
REQUIRE_VERCEL_CHECK="false"
COMMIT_CHANGES="false"
OPEN_PR="false"
YES="false"
CHECK_NAME="quality-gate"
CREATE_PR_BRANCH="true"
PR_BRANCH_NAME=""
VERCEL_PROJECT_NAME=""

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

if [[ -t 1 ]]; then
  C_RESET=$'\033[0m'
  C_BOLD=$'\033[1m'
  C_RED=$'\033[31m'
  C_GREEN=$'\033[32m'
  C_YELLOW=$'\033[33m'
  C_BLUE=$'\033[34m'
else
  C_RESET=""
  C_BOLD=""
  C_RED=""
  C_GREEN=""
  C_YELLOW=""
  C_BLUE=""
fi

info() { echo "${C_BLUE}${C_BOLD}[info]${C_RESET} $*"; }
warn() { echo "${C_YELLOW}${C_BOLD}[warn]${C_RESET} $*"; }
error() { echo "${C_RED}${C_BOLD}[error]${C_RESET} $*" >&2; }
ok() { echo "${C_GREEN}${C_BOLD}[ok]${C_RESET} $*"; }

usage() {
  cat <<'EOF'
Usage:
  init_vercel_github_baseline.sh --app-dir <path> [options]

Optional:
  --app-dir <path>               App directory to target (default: .)
  --install "<cmd>"              Install command
  --test "<cmd>"                 Test command
  --lint "<cmd>"                 Lint command
  --build "<cmd>"                Build command
  --check-name "<name>"          Check/job name (default: quality-gate)
  --no-pr-branch                 Do not auto-create a feature branch from main
  --pr-branch-name "<name>"      Branch name to create for PR workflow
  --vercel-project "<name>"      Vercel project name (default: git repo name)
  --link-vercel                  Run `npx vercel link`
  --add-readme-section           Append deployment section to README.md
  --apply-branch-protection      Apply required checks on main via GitHub API
  --require-vercel-check         Also require "Vercel" check in branch protection
  --commit                       Create one commit with generated files
  --open-pr                      Push branch + open PR with gh (requires --commit)
  --yes                          Skip confirmation prompts
  -h, --help                     Show help
EOF
}

prompt_default() {
  local prompt="$1"
  local default_value="$2"
  local input=""
  read -r -p "$prompt [$default_value]: " input
  if [[ -z "${input:-}" ]]; then
    echo "$default_value"
  else
    echo "$input"
  fi
}

prompt_yes_no_default() {
  local prompt="$1"
  local default_answer="${2:-y}"
  local suffix="[y/N]"
  if [[ "$default_answer" == "y" ]]; then suffix="[Y/n]"; fi
  local ans=""
  read -r -p "$prompt $suffix: " ans
  if [[ -z "${ans:-}" ]]; then
    [[ "$default_answer" == "y" ]]
    return
  fi
  [[ "$ans" =~ ^[Yy]$ ]]
}

confirm() {
  local prompt="$1"
  if [[ "$YES" == "true" ]]; then
    return 0
  fi
  read -r -p "$prompt [y/N]: " ans
  [[ "${ans:-}" =~ ^[Yy]$ ]]
}

ensure_clean_repo() {
  local dirty="false"
  if ! git diff --quiet; then dirty="true"; fi
  if ! git diff --cached --quiet; then dirty="true"; fi
  if [[ -n "$(git ls-files --others --exclude-standard)" ]]; then dirty="true"; fi
  if [[ "$dirty" == "true" ]]; then
    error "Working tree is not clean. Please commit/stash/discard changes first."
    echo "Run: git status --short"
    exit 1
  fi
  ok "Working tree is clean."
}

ensure_branch_synced() {
  local branch upstream ahead behind
  branch="$(git rev-parse --abbrev-ref HEAD)"
  upstream="$(git rev-parse --abbrev-ref --symbolic-full-name '@{u}' 2>/dev/null || true)"

  if [[ -z "$upstream" ]]; then
    warn "Branch '$branch' has no upstream tracking branch."
    warn "Set one with: git branch --set-upstream-to origin/$branch $branch"
    if ! confirm "Continue without remote sync check?"; then exit 1; fi
    return
  fi

  info "Current branch: $branch (tracking $upstream)"
  if confirm "Fetch latest remote refs now (git fetch)?"; then
    git fetch --prune
  else
    warn "Skipping fetch; sync check may be stale."
  fi

  ahead="$(git rev-list --left-right --count HEAD...@{u} | awk '{print $1}')"
  behind="$(git rev-list --left-right --count HEAD...@{u} | awk '{print $2}')"

  if [[ "$ahead" == "0" && "$behind" == "0" ]]; then
    ok "Branch is up to date with $upstream."
    return
  fi
  if [[ "$behind" != "0" && "$ahead" == "0" ]]; then
    warn "Local branch is behind upstream by $behind commit(s)."
    if confirm "Run safe pull now (git pull --ff-only)?"; then
      git pull --ff-only
      ok "Pulled latest changes."
      return
    fi
    error "Repo must be up to date before continuing."
    exit 1
  fi
  if [[ "$ahead" != "0" && "$behind" == "0" ]]; then
    warn "Local branch is ahead of upstream by $ahead commit(s). Push first, then rerun."
    exit 1
  fi
  error "Branch has diverged from upstream (ahead $ahead, behind $behind). Resolve first."
  exit 1
}

while [[ $# -gt 0 ]]; do
  case "$1" in
    --app-dir) APP_DIR="$2"; shift 2 ;;
    --install) INSTALL_CMD="$2"; shift 2 ;;
    --test) TEST_CMD="$2"; shift 2 ;;
    --lint) LINT_CMD="$2"; shift 2 ;;
    --build) BUILD_CMD="$2"; shift 2 ;;
    --check-name) CHECK_NAME="$2"; shift 2 ;;
    --no-pr-branch) CREATE_PR_BRANCH="false"; shift 1 ;;
    --pr-branch-name) PR_BRANCH_NAME="$2"; shift 2 ;;
    --vercel-project) VERCEL_PROJECT_NAME="$2"; shift 2 ;;
    --link-vercel) LINK_VERCEL="true"; shift 1 ;;
    --add-readme-section) ADD_README="true"; shift 1 ;;
    --apply-branch-protection) APPLY_BP="true"; shift 1 ;;
    --require-vercel-check) REQUIRE_VERCEL_CHECK="true"; shift 1 ;;
    --commit) COMMIT_CHANGES="true"; shift 1 ;;
    --open-pr) OPEN_PR="true"; shift 1 ;;
    --yes) YES="true"; shift 1 ;;
    -h|--help) usage; exit 0 ;;
    *) error "Unknown arg: $1"; usage; exit 1 ;;
  esac
done

if [[ -z "$APP_DIR" ]]; then
  if [[ "$YES" == "true" ]]; then APP_DIR="."; else APP_DIR="$(prompt_default "App directory to target" ".")"; fi
fi

if [[ ! -d ".git" ]]; then
  error "Run this from a git repo root."
  exit 1
fi

MANIFEST_FILE=".git2prod.json"
if [[ -f "$MANIFEST_FILE" ]]; then
  EXISTING_VERSION="$(grep -oE '"version"[[:space:]]*:[[:space:]]*"[^"]*"' "$MANIFEST_FILE" 2>/dev/null | sed 's/.*"\([^"]*\)".*/\1/' || echo "unknown")"
  info "Existing git2prod manifest: version=$EXISTING_VERSION"
  if ! confirm "Continue (will update manifest)?"; then
    exit 0
  fi
fi

info "Preflight: ensuring clean, up-to-date repository state..."
ensure_clean_repo
ensure_branch_synced

CURRENT_BRANCH="$(git rev-parse --abbrev-ref HEAD)"
if [[ "$CURRENT_BRANCH" != "main" ]]; then
  error "Start from main branch. Current branch: $CURRENT_BRANCH"
  exit 1
fi
ok "On main branch."

if [[ -z "$INSTALL_CMD" && -f "$APP_DIR/package-lock.json" ]]; then INSTALL_CMD="npm ci"; fi
if [[ -z "$TEST_CMD" && -f "$APP_DIR/package.json" ]]; then TEST_CMD="npm test --if-present"; fi
if [[ -z "$LINT_CMD" && -f "$APP_DIR/package.json" ]]; then LINT_CMD="npm run lint --if-present"; fi
if [[ -z "$BUILD_CMD" && -f "$APP_DIR/package.json" ]]; then BUILD_CMD="npm run build --if-present"; fi

if [[ "$YES" != "true" ]]; then
  info "Setup wizard (press Enter for defaults)"
  INSTALL_CMD="$(prompt_default "Install command (blank to skip)" "${INSTALL_CMD:-}")"
  TEST_CMD="$(prompt_default "Test command (blank to skip)" "${TEST_CMD:-}")"
  LINT_CMD="$(prompt_default "Lint command (blank to skip)" "${LINT_CMD:-}")"
  BUILD_CMD="$(prompt_default "Build command (blank to skip)" "${BUILD_CMD:-}")"
  CHECK_NAME="$(prompt_default "GitHub check name" "$CHECK_NAME")"
  if prompt_yes_no_default "Create a feature branch for PR workflow?" "y"; then
    CREATE_PR_BRANCH="true"
    if [[ -z "$PR_BRANCH_NAME" ]]; then PR_BRANCH_NAME="chore/vercel-github-baseline-$(date +%Y%m%d-%H%M)"; fi
    PR_BRANCH_NAME="$(prompt_default "Feature branch name" "$PR_BRANCH_NAME")"
  else
    CREATE_PR_BRANCH="false"
  fi
  if prompt_yes_no_default "Run Vercel link now?" "y"; then LINK_VERCEL="true"; else LINK_VERCEL="false"; fi
  if prompt_yes_no_default "Append deployment section to README.md?" "y"; then ADD_README="true"; else ADD_README="false"; fi
  if prompt_yes_no_default "Apply GitHub branch protection on main?" "y"; then APPLY_BP="true"; else APPLY_BP="false"; fi
  if [[ "$APPLY_BP" == "true" ]]; then
    if prompt_yes_no_default "Require Vercel status check too?" "y"; then REQUIRE_VERCEL_CHECK="true"; else REQUIRE_VERCEL_CHECK="false"; fi
  fi
  if prompt_yes_no_default "Create one commit with generated changes?" "y"; then COMMIT_CHANGES="true"; else COMMIT_CHANGES="false"; fi
  if [[ "$COMMIT_CHANGES" == "true" ]]; then
    if prompt_yes_no_default "Push and open PR automatically?" "y"; then OPEN_PR="true"; else OPEN_PR="false"; fi
  fi
fi

if [[ "$CREATE_PR_BRANCH" == "true" ]]; then
  if [[ -z "$PR_BRANCH_NAME" ]]; then PR_BRANCH_NAME="chore/vercel-github-baseline-$(date +%Y%m%d-%H%M)"; fi
  if confirm "Create feature branch '$PR_BRANCH_NAME' now?"; then
    git checkout -b "$PR_BRANCH_NAME"
    ok "Switched to $PR_BRANCH_NAME"
  else
    warn "Continuing on main (not recommended)."
  fi
fi

if [[ "$LINK_VERCEL" == "true" ]]; then
  if [[ -z "$VERCEL_PROJECT_NAME" ]]; then
    ORIGIN_URL="$(git config --get remote.origin.url || true)"
    REPO_BASENAME="$(basename "${ORIGIN_URL:-repo}")"
    VERCEL_PROJECT_NAME="${REPO_BASENAME%.git}"
  fi
  if [[ "$YES" != "true" ]]; then
    VERCEL_PROJECT_NAME="$(prompt_default "Vercel project name" "$VERCEL_PROJECT_NAME")"
  fi
  if confirm "Run 'npx vercel link' now?"; then
    info "Running Vercel link..."
    npx vercel link --project "$VERCEL_PROJECT_NAME"
    ok "Vercel link complete."
  fi
fi

BOOT_ARGS=("--app-dir" "$APP_DIR" "--check-name" "$CHECK_NAME")
if [[ -n "$INSTALL_CMD" ]]; then BOOT_ARGS+=("--install" "$INSTALL_CMD"); fi
if [[ -n "$TEST_CMD" ]]; then BOOT_ARGS+=("--test" "$TEST_CMD"); fi
if [[ -n "$LINT_CMD" ]]; then BOOT_ARGS+=("--lint" "$LINT_CMD"); fi
if [[ -n "$BUILD_CMD" ]]; then BOOT_ARGS+=("--build" "$BUILD_CMD"); fi
if [[ "$APPLY_BP" == "true" ]]; then
  BOOT_ARGS+=("--apply-branch-protection")
  if [[ "$REQUIRE_VERCEL_CHECK" == "true" ]]; then BOOT_ARGS+=("--require-check" "Vercel"); fi
fi

bash "$SCRIPT_DIR/bootstrap_vercel_git_baseline.sh" "${BOOT_ARGS[@]}"
ok "Baseline workflow setup complete."

APPLIED=("quality-gate-workflow")
[[ "$APPLY_BP" == "true" ]] && APPLIED+=("branch-protection")
[[ "$ADD_README" == "true" ]] && APPLIED+=("readme-section")
[[ "$LINK_VERCEL" == "true" ]] && APPLIED+=("vercel-link")

CONFIG_JSON="\"app_dir\": \"$(echo "$APP_DIR" | sed 's/\\/\\\\/g; s/"/\\"/g')\", \"check_name\": \"$(echo "$CHECK_NAME" | sed 's/\\/\\\\/g; s/"/\\"/g')\""
[[ -n "$VERCEL_PROJECT_NAME" ]] && CONFIG_JSON="$CONFIG_JSON, \"vercel_project\": \"$(echo "$VERCEL_PROJECT_NAME" | sed 's/\\/\\\\/g; s/"/\\"/g')\""

# Build applied array as JSON
APPLIED_JSON="["
for i in "${!APPLIED[@]}"; do
  [[ $i -gt 0 ]] && APPLIED_JSON+=", "
  APPLIED_JSON+="\"${APPLIED[$i]}\""
done
APPLIED_JSON+="]"

cat > "$MANIFEST_FILE" << MANIFEST
{
  "version": "v1",
  "applied": $APPLIED_JSON,
  "config": { $CONFIG_JSON }
}
MANIFEST
ok "Wrote $MANIFEST_FILE"

if [[ "$ADD_README" == "true" ]]; then
  if [[ -f "README.md" ]]; then
    if ! grep -q "## Deployment (Vercel + GitHub Baseline)" "README.md"; then
      cat <<'EOF' >> "README.md"

## Deployment (Vercel + GitHub Baseline)

This repo follows a simple default deployment model:

- Vercel handles deployments natively from Git.
- GitHub Actions run quality checks only (no deploy jobs).
- Preview deploys come from PR/branch pushes.
- Production deploys come from merges/pushes to `main`.

Recommended one-time settings:

1. In Vercel, import this repository and set Production Branch to `main`.
2. In GitHub branch protection, require the CI check and `Vercel` status (if enabled).
3. Keep required environment variables in Vercel (Production/Preview).
EOF
      echo "Appended deployment section to README.md"
    else
      echo "README.md already has deployment section; skipping."
    fi
  else
    echo "README.md not found; skipping README section."
  fi
fi

if [[ "$COMMIT_CHANGES" == "true" ]]; then
  if confirm "Create one commit with generated baseline changes?"; then
    info "Creating commit..."
    git add .github/workflows/quality-gate.yml README.md "$MANIFEST_FILE" 2>/dev/null || true
    git commit -m "$(cat <<'EOF'
bootstrap vercel + github deployment baseline

Add a checks-only GitHub workflow and deployment docs to support Vercel-native preview/production deployments with required merge gates.
EOF
)"
    ok "Commit created."
  fi
fi

if [[ "$OPEN_PR" == "true" ]]; then
  if [[ "$COMMIT_CHANGES" != "true" ]]; then error "--open-pr requires --commit"; exit 1; fi
  if ! command -v gh >/dev/null 2>&1; then error "gh CLI is required for --open-pr"; exit 1; fi
  BRANCH_NOW="$(git rev-parse --abbrev-ref HEAD)"
  if [[ "$BRANCH_NOW" == "main" ]]; then error "Refusing to open PR from main."; exit 1; fi
  if confirm "Push '$BRANCH_NOW' and open PR now?"; then
    git push -u origin "$BRANCH_NOW"
    gh pr create --base main --fill
    ok "PR opened."
  fi
fi

echo
ok "Done."
echo "Next:"
echo "1) Confirm CI check passes + Vercel preview deploy appears."
echo "2) Merge to main to trigger production deploy."
