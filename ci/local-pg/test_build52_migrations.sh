#!/usr/bin/env bash
# Compatibility entry point for the PostgreSQL 17 Build 52 migration proposal suite.
set -euo pipefail
exec "$(cd "$(dirname "$0")" && pwd)/test_build51_drafts.sh" "$@"
