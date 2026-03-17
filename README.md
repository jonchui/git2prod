# git2prod

One command to bootstrap a GitHub repo for safe, Vercel-native deployment.

`git2prod` adds a practical baseline:
- GitHub Actions quality gates (checks only; no custom deploy jobs)
- Main branch protection with required checks
- Optional Vercel linking
- Optional README deployment section
- Optional commit + PR open flow

## One-line run (from any cloned repo)

Run this from the target repository root:

```bash
curl -fsSL https://raw.githubusercontent.com/jonchui/git2prod/main/install.sh | bash
```

## Versioning

- `v1`: Vercel + GitHub baseline
- `v2`: planned adapters (Fly.io and others)

## Philosophy

Use platform defaults instead of custom orchestration:
- Vercel handles preview/prod deployments from Git
- GitHub handles required merge gates
