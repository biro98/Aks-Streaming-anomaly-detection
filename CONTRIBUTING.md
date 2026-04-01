# Contributing to AKS Streaming Anomaly Detection

Thank you for considering contributing! This document explains how to get
started, the coding standards we follow, and the pull-request workflow.

## Prerequisites

| Tool | Version | Check |
|------|---------|-------|
| Python | >= 3.12 | `python --version` |
| uv | latest | `uv --version` |
| Terraform | >= 1.5 | `terraform --version` |
| Helm | >= 3.12 | `helm version` |
| Docker | latest | `docker --version` |
| pre-commit | latest | `pre-commit --version` |

## Local Setup

```bash
# Clone the repo
git clone https://github.com/<owner>/Aks-Streaming-anomaly-detection.git
cd Aks-Streaming-anomaly-detection

# Bootstrap dependencies and pre-commit hooks
make init

# Run linters
make lint

# Run tests
make test
```

## Branch Naming

| Prefix | Purpose |
|--------|---------|
| `feat/` | New features |
| `fix/` | Bug fixes |
| `docs/` | Documentation only |
| `refactor/` | Code changes that don't add functionality |
| `ci/` | CI/CD pipeline changes |
| `infra/` | Terraform / infrastructure changes |

## Coding Standards

- **Python**: We use [ruff](https://docs.astral.sh/ruff/) for linting and
  formatting, and [mypy](https://mypy-lang.org/) for type checking.  All
  checks run automatically via pre-commit hooks and CI.
- **Terraform**: `terraform fmt` and `tflint` are enforced in pre-commit.
- **Helm**: `helm lint` runs in CI on every PR.
- **Commit messages**: Follow [Conventional Commits](https://www.conventionalcommits.org/)
  (e.g., `feat: add finance model`, `fix: correct scoring threshold`).

## Pull Request Workflow

1. Fork the repo and create a feature branch from `main`.
2. Make your changes. Keep commits small and focused.
3. Ensure `make lint` and `make test` pass locally.
4. Push and open a PR against `main`.
5. At least **one approving review** is required before merging.
6. CI must pass (lint, test, Helm lint, dashboard build).

## Adding a New Service

1. Create `services/<name>/` with `main.py`, `pyproject.toml`, `Dockerfile`.
2. Add tests in `services/<name>/tests/`.
3. Create a Helm template in `k8s/base/templates/<name>.yaml`.
4. Add the service to `values.yaml` and the `SERVICES` list in `Makefile`.
5. Wire up Workload Identity in `infra/terraform/modules/workload_identity/`.

## Reporting Issues

Please use [GitHub Issues](../../issues) with the appropriate template
(bug report or feature request).
