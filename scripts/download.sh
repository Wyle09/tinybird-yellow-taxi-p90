#!/usr/bin/env bash
set -euo pipefail

MONTH="${MONTH:-2025-11}"
URL="https://d37ci6vzurychx.cloudfront.net/trip-data/yellow_tripdata_${MONTH}.parquet"
OUT_DIR="data"
OUT_FILE="${OUT_DIR}/yellow_tripdata_${MONTH}.parquet"

mkdir -p "${OUT_DIR}"

if [[ -f "${OUT_FILE}" ]]; then
  exit 0
fi

curl -fL "${URL}" -o "${OUT_FILE}"
