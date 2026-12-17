#!/usr/bin/env bash
# Decides what Maestro should run and exports it as FLOW_TARGET.
#   SCRIPT_URL set  -> download that single flow file and run only it
#   SCRIPT_URL empty -> run every flow in maestro/$FLOW
# Inputs arrive as environment variables (never interpolated into the script text).
set -euo pipefail

FLOW="${FLOW:-login}"
SCRIPT_URL="${SCRIPT_URL:-}"

if [ -n "$SCRIPT_URL" ]; then
  case "$SCRIPT_URL" in
    https://*) ;;
    *) echo "script_url must start with https://" >&2; exit 1 ;;
  esac
  mkdir -p maestro/custom
  # Saved under maestro/ so the script can use "runFlow: ../subflows/open_login.yaml".
  curl --fail --silent --show-error --location --proto '=https' \
    --max-filesize 1048576 "$SCRIPT_URL" -o maestro/custom/uploaded.yaml
  if ! grep -q '^appId:' maestro/custom/uploaded.yaml; then
    echo "The downloaded file is not a Maestro flow (no 'appId:' line). Use a raw URL." >&2
    exit 1
  fi
  TARGET="maestro/custom/uploaded.yaml"
  echo "Running uploaded script from $SCRIPT_URL"
else
  TARGET="maestro/$FLOW"
  if [ ! -d "$TARGET" ]; then
    echo "No folder $TARGET. Add flows there or pass script_url." >&2
    exit 1
  fi
  echo "Running committed flows in $TARGET"
fi

echo "FLOW_TARGET=$TARGET" >> "$GITHUB_ENV"
