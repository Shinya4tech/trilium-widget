#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
if [[ $# -lt 1 || $# -gt 2 || ! "$1" =~ ^[A-Z0-9]{10}$ || ( $# -eq 2 && "${2:-}" != "--no-open" ) ]]; then
  echo "Usage: ./setup.sh YOUR_10_CHARACTER_APPLE_TEAM_ID [--no-open]"
  exit 1
fi
if ! command -v xcodegen >/dev/null; then
  echo "Install XcodeGen first: brew install xcodegen"
  exit 1
fi
# This file is local to each developer and is excluded from Git.
cat > Local.xcconfig <<CFG
TODO_TEAM_ID = $1
TODO_BUNDLE_ID = com.triliumtodo.$(echo "$1" | tr '[:upper:]' '[:lower:]')
CFG
xcodegen generate
if [[ "${2:-}" != "--no-open" ]]; then open TriliumTodo.xcodeproj; fi
