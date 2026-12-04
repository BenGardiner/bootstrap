#!/bin/bash
# ─────────────────────────────────────────
# Standalone Miniconda3 installer for Linux.
# ─────────────────────────────────────────
# Idempotent: skips if miniconda3 already exists at $HOME.
# Usage:
#   ./install_miniconda.sh
#   ./install_miniconda.sh --force
# ─────────────────────────────────────────

set -euo pipefail
GREEN='\033[0;32m'
GRAY='\033[0;90m'
CYAN='\033[0;36m'

CONDA_PATH="$HOME/miniconda3"
URL="https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh"
TMP_EXE="/tmp/miniconda-install.sh"

if [ "$1" = "--force" ]; then
    FORCE=1
else
    FORCE=0
fi

if [ ! "$FORCE" -eq 1 ] && [ -d "$CONDA_PATH" ]; then
    echo -e "${GRAY}[SKIP] Miniconda3 already installed at $CONDA_PATH${NC}"
    echo -e "${GRAY}[  ] Run: $0 --force to reinstall.${NC}"
    exit 0
fi

echo -e "${CYAN}[INSTALL] Miniconda3 (Python 3.13) → $CONDA_PATH${NC}"

# Download
if [ ! -f "$TMP_EXE" ]; then
    echo "[  ] Downloading from $URL ..."
    curl -fSL -o "$TMP_EXE" "$URL"
    echo -e "${GREEN}[OK]  Downloaded${NC}"
else
    echo -e "${GREEN}[OK]  Download cached${NC}"
fi

# Install
echo "[  ] Installing silently..."
bash "$TMP_EXE" -b -p "$CONDA_PATH"
rm -f "$TMP_EXE"
echo -e "${GREEN}[OK]  Miniconda3 installed at $CONDA_PATH${NC}"

# Add to .bashrc
if ! grep -q "miniconda3" ~/.bashrc 2>/dev/null; then
    echo "" >> ~/.bashrc
    echo "eval \"\$($CONDA_PATH/bin/conda shell.bash hook)\"" >> ~/.bashrc
    echo -e "${GREEN}[OK]  Added to .bashrc (restart terminal or: source ~/.bashrc)${NC}"
else
    echo -e "${GRAY}[OK]  Already in .bashrc${NC}"
fi

echo ""
echo -e "${CYAN}[DONE] Miniconda3 installation complete.${NC}"
