#!/usr/bin/env bash
# Builds the five course report PDFs from the HTML sources in this folder
# with headless Chrome or Chromium.
#
# Usage:  bash reports/source/build.sh [output-dir]   (default: reports/)
# Set CHROME to the browser binary if it is not found automatically.
set -euo pipefail

here="$(cd "$(dirname "$0")" && pwd)"
out="${1:-$here/..}"
mkdir -p "$out"
out="$(cd "$out" && pwd)"

find_chrome() {
  if [ -n "${CHROME:-}" ]; then echo "$CHROME"; return; fi
  for candidate in \
    "/c/Program Files/Google/Chrome/Application/chrome.exe" \
    "/c/Program Files (x86)/Microsoft/Edge/Application/msedge.exe" \
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" \
    google-chrome google-chrome-stable chromium chromium-browser; do
    if [ -x "$candidate" ] || command -v "$candidate" >/dev/null 2>&1; then
      echo "$candidate"; return
    fi
  done
  echo "Chrome or Chromium not found; set CHROME" >&2
  exit 1
}

# Chrome on Windows needs Windows paths; elsewhere paths pass through unchanged.
native_path() {
  if command -v cygpath >/dev/null 2>&1; then cygpath -m "$1"; else echo "$1"; fi
}

chrome="$(find_chrome)"
profile="$(mktemp -d)"
trap 'rm -rf "$profile"' EXIT

build() {
  local src="$1" pdf="$2"
  "$chrome" --headless --disable-gpu --no-pdf-header-footer \
    --user-data-dir="$(native_path "$profile")" \
    --print-to-pdf="$(native_path "$out/$pdf")" \
    "file:///$(native_path "$here/$src" | sed 's#^/##')" 2>/dev/null
  echo "built $out/$pdf"
}

build report1.html Flintstones_Report1_Project_Proposal.pdf
build report2.html Flintstones_Report2_Requirements.pdf
build report3.html Flintstones_Report3_Design_and_Architecture.pdf
build report4.html Flintstones_Report4_Implementation.pdf
build report5.html Flintstones_Report5_Testing_Quality_and_Demo.pdf
