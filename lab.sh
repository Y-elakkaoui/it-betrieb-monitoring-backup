#!/usr/bin/env bash
# Steuerung des Labs
set -euo pipefail
cd "$(dirname "$0")"
case "${1:-}" in
  up)   scripts/setup.sh ;;
  test) tests/abnahmetest.sh ;;
  down) docker compose down -v && rm -rf .build ;;
  *)    echo "Verwendung: ./lab.sh up | test | down"; exit 1 ;;
esac
