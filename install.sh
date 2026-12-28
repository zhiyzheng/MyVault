#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
/usr/bin/python3 Tools/install.py "$@"
if [[ $# -eq 0 ]]; then bash check-apps.sh; fi
