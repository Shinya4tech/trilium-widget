#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")"
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
swiftc Shared/TodoHTML.swift Shared/Language.swift Shared/JournalCalendar.swift Tests/main.swift -o "$tmp/test"
"$tmp/test"
