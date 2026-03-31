"""Pre-flight environment validator — checks that all required vars and tools exist."""

from __future__ import annotations

import os
import shutil
import sys

REQUIRED_TOOLS = ["az", "terraform", "docker", "kubectl", "helm", "gh"]

REQUIRED_ENV = [
    "AZURE_SUBSCRIPTION_ID",
    "EVENTHUB_NAMESPACE",
    "EVENTHUB_NAME",
    "STORAGE_ACCOUNT_NAME",
    "KEYVAULT_URI",
]


def check_tools() -> list[str]:
    missing = [t for t in REQUIRED_TOOLS if shutil.which(t) is None]
    return missing


def check_env(network_mode: str | None = None) -> list[str]:
    missing = [v for v in REQUIRED_ENV if not os.getenv(v)]
    if network_mode == "private":
        for extra in ("AKS_PRIVATE_DNS_ZONE_ID",):
            if not os.getenv(extra):
                missing.append(extra)
    return missing


def main() -> None:
    errors: list[str] = []

    missing_tools = check_tools()
    if missing_tools:
        errors.append(f"Missing tools: {', '.join(missing_tools)}")
    else:
        print("[OK] All required CLI tools found.")

    nm = os.getenv("NETWORK_MODE")
    missing_env = check_env(nm)
    if missing_env:
        errors.append(f"Missing env vars: {', '.join(missing_env)}")
    else:
        print("[OK] All required environment variables set.")

    if errors:
        print("\n[FAIL] Validation errors:", file=sys.stderr)
        for e in errors:
            print(f"  - {e}", file=sys.stderr)
        sys.exit(1)

    print("\n[OK] Environment validated — ready to deploy.")


if __name__ == "__main__":
    main()
