#!/usr/bin/env bash
set -euo pipefail

REPO_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$REPO_ROOT"

mkdir -p artifacts

echo "Compilation de monitor_sender..."
{
    cmake -S . -B build -DCMAKE_BUILD_TYPE=Release
    cmake --build build
} 2>&1 | tee artifacts/build.log

echo "Compilation reussie : build/monitor_sender"
