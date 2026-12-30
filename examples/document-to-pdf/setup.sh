#!/bin/bash
# The Python Runner runs this as root at every container start, after pip install,
# and stops the container if it fails or takes more than 300 seconds.
set -euo pipefail

echo "setup.sh: installing LibreOffice, started $(date -u +%H:%M:%SZ)"
start=$SECONDS

apt-get update
# carlito, caladea and liberation have the same metrics as Calibri, Cambria,
# Arial, Times New Roman and Courier New.
apt-get install -y --no-install-recommends \
  libreoffice-writer-nogui \
  libreoffice-calc-nogui \
  fonts-liberation \
  fonts-crosextra-carlito \
  fonts-crosextra-caladea
rm -rf /var/lib/apt/lists/*

echo "setup.sh: finished $(date -u +%H:%M:%SZ) after $((SECONDS - start)) seconds"
