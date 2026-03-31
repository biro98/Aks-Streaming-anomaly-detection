# Branch Protection

## Rules on `main`

| Setting                               | Value  |
| ------------------------------------- | ------ |
| Required status checks (strict)      | Init, Validate, Plan, Lint & Test, Helm Lint, Dashboard Build |
| Required approving reviews            | 1      |
| Dismiss stale reviews                 | Yes    |
| Require review from code owners       | No     |
| Allow force pushes                    | No     |
| Allow deletions                       | No     |

## Setup

Branch protection is configured via `gh api` with the following rules.

To verify:
```bash
gh api repos/<owner>/<repo>/branches/main/protection
```

To update (example — add a new required status check):
```bash
gh api repos/<owner>/<repo>/branches/main/protection \
  --method PUT \
  -f required_status_checks='{"strict":true,"contexts":["Init","Validate","Plan","Lint & Test","Helm Lint","Dashboard Build"]}' \
  -f enforce_admins=false \
  -f required_pull_request_reviews='{"dismiss_stale_reviews":true,"required_approving_review_count":1}' \
  -f restrictions=null \
  -F allow_force_pushes=false \
  -F allow_deletions=false
```

## Notes

- The `production` GitHub Environment is required for the terraform apply job and can have an additional approval gate.
- Status checks reference job names from `terraform.yml` (`Init`, `Validate`, `Plan`) and `ci.yml` (`Lint & Test`, `Helm Lint`, `Dashboard Build`).
- All workflows run on a self-hosted runner (GitHub-hosted runners are disabled for this enterprise repository).
