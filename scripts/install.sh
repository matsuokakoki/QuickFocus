#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
bash scripts/build.sh
mkdir -p "$HOME/Applications"
ditto dist/QuickFocus.app "$HOME/Applications/QuickFocus.app"
open "$HOME/Applications/QuickFocus.app"
echo "Installed: $HOME/Applications/QuickFocus.app"
