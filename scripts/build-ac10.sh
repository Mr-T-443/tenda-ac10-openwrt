#!/usr/bin/env bash
# SPDX-License-Identifier: GPL-2.0-only
# Standalone wrapper delegating to the canonical reproducible build script.
set -euo pipefail
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
exec "$SCRIPT_DIR/ac10-assemble-build.sh" "$@"
