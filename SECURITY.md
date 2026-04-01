# Security Policy

## Supported Versions

| Version | Supported |
|---------|-----------|
| main (latest) | Yes |

## Reporting a Vulnerability

If you discover a security vulnerability in this project, please report it
responsibly:

1. **Do NOT open a public GitHub issue.**
2. Email the maintainers or use
   [GitHub Security Advisories](../../security/advisories/new) to report the
   vulnerability privately.
3. Include a description of the vulnerability, steps to reproduce, and any
   potential impact.

We will acknowledge receipt within **48 hours** and aim to release a fix
within **7 days** for critical issues.

## Security Practices

This project follows these security practices:

- **Zero secrets in code** — All credentials use Azure Workload Identity
  (OIDC federated tokens). No passwords, connection strings, or API keys are
  stored in the repository.
- **OIDC authentication** — CI/CD pipelines authenticate to Azure via
  OpenID Connect; no long-lived service principal secrets.
- **Least-privilege RBAC** — Each microservice has a dedicated Managed
  Identity with only the roles it needs.
- **Private networking** — Private mode deploys with Private Endpoints,
  private AKS API server, and Private DNS zones.
- **Dependency management** — Dependencies are pinned with upper-bound
  constraints. Dependabot monitors npm, Terraform, and GitHub Actions
  for updates (Python uses loose ranges resolved at install time).
- **Pre-commit hooks** — Private key detection, large file prevention,
  and lint checks run on every commit.
- **Branch protection** — `main` requires PR reviews and passing CI checks.

## Threat Model

See [docs/threat-model.md](docs/threat-model.md) for a detailed threat model
covering data exfiltration, model poisoning, credential theft, and more.
