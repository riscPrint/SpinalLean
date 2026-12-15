#!/usr/bin/env bash
set -eu
exec "${RVW_LOCK_PYTHON:-python3}" -I "$(dirname "$0")/lock.py" "$@"
