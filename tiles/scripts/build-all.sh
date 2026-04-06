#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"

"$ROOT/build-one.sh" casino
"$ROOT/build-one.sh" conference

echo "All tile sets rebuilt."
