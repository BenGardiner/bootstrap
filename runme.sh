#!/bin/bash
# ─────────────────────────────────────────
# Bootstrap script for Linux — development toolchain setup.
# ─────────────────────────────────────────
# Phases: 1 (CLI), 1.5 (Oh-My-Posh), 2 (Miniconda3), 3 (Python tools)
# No Docker/WSL2 on Linux. No Go. No conda env creation.
# ─────────────────────────────────────────

set -euo pipefail
GREEN='\033[0;32m'
YELLOW='\033[1;33m'
CYAN='\033[0;36m'
GRAY='\033[0;90m'
RED='\033[0;31m'
NC='\033[0m'

log_ok()  { echo -e "${GREEN}[OK]  $1${NC}"; }
log_skip(){ echo -e "${GRAY}[SKIP] $1${NC}"; }
log_install() { echo -e "${YELLOW}[INSTALL] $1${NC}"; }
log_warn() { echo -e "${YELLOW}[WARN] $1${NC}"; }

echo ""
echo -e "${CYAN}========================================${NC}"
echo -e "${CYAN}  Linux Bootstrap — Dev Toolchain${NC}"
echo -e "${CYAN}========================================${NC}"
echo ""

# ─────────────────────────────────────────
# Phase 1: Install core CLI tools (apt/snap/pip)
# ─────────────────────────────────────────
echo -e "${CYAN}[Phase 1] Core CLI tools${NC}"

install_if_missing() {
    local cmd=$1
    local name=$2
    if command -v "$cmd" &>/dev/null; then
        log_skip "$name already available ($cmd)"
    else
        log_install "$name"
        if command -v apt &>/dev/null; then
            sudo apt-get update -qq
            sudo apt-get install -y "$cmd"
            log_ok "$name installed"
        elif command -v snap &>/dev/null; then
            sudo snap install "$cmd" --classic 2>/dev/null && log_ok "$name (snap)" || {
                log_warn "$name: apt failed and snap unavailable — install manually"
            }
        else
            log_warn "$name: no package manager found (apt/snap)"
        fi
    fi
}

# Tools available in Ubuntu repos
TOOLS=(
    git git-gui git-doc
    ripgrep rg
    jq
    dos2unix
    coreutils
    unzip
    curl wget
    make gcc
    tmux
    htop
    tree
)
# Note: GitHub CLI, Oh-My-Posh, jq, unison may not be in Ubuntu repos
# We install what we can and note what's missing

log_skip "Note: Some tools (GitHub CLI, jq, Oh-My-Posh) are not in Ubuntu repos."
log_skip "They will need manual installation or a third-party repo."

# ─────────────────────────────────────────
# Phase 1.5: Oh-My-Posh prompt setup
# ─────────────────────────────────────────
echo ""
echo -e "${CYAN}[Phase 1.5] Oh-My-Posh prompt (onehalf.minimal)${NC}"

if command -v oh-my-posh &>/dev/null; then
    log_ok "oh-my-posh detected: $(oh-my-posh version --json 2>/dev/null | head -1 || echo 'unknown')"
else
    log_install "Oh-My-Posh (npm install)"
    npm install --global oh-my-posh 2>/dev/null
    if command -v oh-my-posh &>/dev/null; then
        log_ok "Oh-My-Posh installed via npm"
    else
        # Alternative: apt or snap
        log_warn "npm install failed — try: winget install JanDeDobbeleer.OhMyPosh or brew install oh-my-posh"
    fi
fi

# Ensure prompt in .bashrc
PROMPT_LINE="oh-my-posh init bash --config 'onehalf.minimal' | source"
if [ -f ~/.bashrc ] && grep -q "oh-my-posh" ~/.bashrc 2>/dev/null; then
    log_skip "Oh-My-Posh already in .bashrc"
elif [ -f ~/.zshrc ] && grep -q "oh-my-posh" ~/.zshrc 2>/dev/null; then
    log_skip "Oh-My-Posh already in .zshrc"
else
    log_install "Adding Oh-My-Posh prompt to .bashrc"
    echo "" >> ~/.bashrc
    echo "$PROMPT_LINE" >> ~/.bashrc
    log_ok "Added to .bashrc (restart terminal or: source ~/.bashrc)"
fi

# ─────────────────────────────────────────
# Phase 2: Miniconda3 install
# ─────────────────────────────────────────
echo ""
echo -e "${CYAN}[Phase 2] Miniconda3 (Python 3.13)${NC}"

CONDA_PATH="$HOME/miniconda3"
if [ -d "$CONDA_PATH" ]; then
    log_skip "Miniconda3 already installed at $CONDA_PATH"
else
    log_install "Downloading and installing Miniconda3..."
    CONDA_EXE=$(mktemp /tmp/Miniconda3-XXXXXX.sh)
    curl -fSL -o "$CONDA_EXE" https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh
    bash "$CONDA_EXE" -b -p "$CONDA_PATH"
    rm -f "$CONDA_EXE"
    log_ok "Miniconda3 installed at $CONDA_PATH"
fi

# Add conda to .bashrc if not already present
if grep -q "miniconda3" ~/.bashrc 2>/dev/null; then
    log_skip "Conda already in .bashrc"
else
    log_install "Adding conda init to .bashrc"
    echo "" >> ~/.bashrc
    echo 'eval "$('"$CONDA_PATH"'/bin/conda shell.bash hook)"' >> ~/.bashrc
    log_ok "Added to .bashrc (restart or: source ~/.bashrc)"
fi

# ─────────────────────────────────────────
# Phase 3: Python tools
# ─────────────────────────────────────────
echo ""
echo -e "${CYAN}[Phase 3] Python toolchain${NC}"

PYTHON="$CONDA_PATH/bin/python3"
PIP="$CONDA_PATH/bin/pip3"

if [ -f "$PYTHON" ]; then
    log_ok "Python found: $($PYTHON --version)"
    for tool in ruff pre-commit mypy pylint black; do
        if "$PIP" show "$tool" &>/dev/null; then
            log_skip "$tool already installed"
        else
            log_install "$tool"
            "$PIP" install "$tool" && log_ok "$tool installed"
        fi
    done
else
    log_warn "Miniconda3 Python not found — Phase 2 may have failed"
fi

# ─────────────────────────────────────────
# Phase 6: Verification
# ─────────────────────────────────────────
echo ""
echo -e "${CYAN}[Phase 6] Verification checklist${NC}"
echo ""

all_pass=true
check_cmd() {
    local name=$1
    shift
    if "$@" &>/dev/null; then
        echo -e "${GREEN}[PASS] $name${NC}"
    else
        echo -e "${RED}[FAIL] $name${NC}"
        all_pass=false
    fi
}

check_cmd "Git" git --version
check_cmd "RipGrep" rg --version
check_cmd "jq" jq --version
check_cmd "Oh-My-Posh" oh-my-posh --version
check_cmd "Miniconda3" "$PYTHON" --version
check_cmd "ruff" ruff --version 2>/dev/null || "$PIP" run ruff --version
check_cmd "pre-commit" pre-commit --version 2>/dev/null || "$PIP" run pre-commit --version
check_cmd "mypy" mypy --version 2>/dev/null || "$PIP" run mypy --version

echo ""
if $all_pass; then
    echo -e "${GREEN}========================================${NC}"
    echo -e "${GREEN}  ALL CHECKS PASSED ✓${NC}"
    echo -e "${GREEN}========================================${NC}"
else
    echo -e "${YELLOW}========================================${NC}"
    echo -e "${YELLOW}  SOME CHECKS FAILED — review above${NC}"
    echo -e "${YELLOW}========================================${NC}"
fi
echo ""
echo -e "${CYAN}[DONE] Linux bootstrap complete."
echo -e "${CYAN}       Restart terminal or: source ~/.bashrc${NC}"
