#!/usr/bin/env bash
# Launch the KICKR Bike trainer simulator (Phase 1 FTMS MVP).
# Must run on a Raspberry Pi (or other BlueZ host) with root / D-Bus access.
set -euo pipefail
cd "$(dirname "$0")"
exec sudo python3 trainer.py "$@"
