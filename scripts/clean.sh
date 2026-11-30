#!/usr/bin/env bash
set -euo pipefail

# On se place toujours a la racine du depot
REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

rm -rf -- build artifacts
echo "Nettoyage termine (build/ et artifacts/ supprimes)."
