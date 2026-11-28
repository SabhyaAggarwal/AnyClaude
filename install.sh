#!/bin/sh
# anyclaude installer
# Usage:
#   curl -fsSL https://raw.githubusercontent.com/SabhyaAggarwal/AnyClaude/main/install.sh | sh
#
# Supports macOS (installs Homebrew if needed), most Linux distros, WSL,
# and Windows via Docker (from Git Bash).
#
# Everything lives inside main(), which is only called on the very last line.
# If the download is cut off halfway, main never runs, so nothing half-happens.

set -eu

# Where files are downloaded from. Change these if the repo moves.
REPO_RAW="https://raw.githubusercontent.com/SabhyaAggarwal/AnyClaude/main"
SCRIPT_URL="$REPO_RAW/anyclaude.fish"
DOCKERFILE_URL="$REPO_RAW/Dockerfile"
HOMEBREW_INSTALL_URL="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh"

# Where the command gets installed.
BIN_DIR="$HOME/.local/bin"

NEED_NEW_TERMINAL=0

say() { printf '%s\n' "$*"; }
fail() { printf 'Error: %s\n' "$*" >&2; exit 1; }
has() { command -v "$1" >/dev/null 2>&1; }

# ---------------------------------------------------------------------------
# Asking questions
# This script is usually piped into sh, so answers are read from the terminal
# directly (/dev/tty) instead of from normal input.
# ---------------------------------------------------------------------------

need_terminal() {
    [ -r /dev/tty ] || fail "can't ask questions because there's no terminal. Run this in a terminal."
}

confirm() {
    need_terminal
    printf 'Should I continue with the install? [y/N] '
    read -r answer </dev/tty
    case "$answer" in
        y|Y|yes|Yes|YES) say "" ;;
        *) say "Install cancelled. Nothing was changed."; exit 0 ;;
    esac
}

# ---------------------------------------------------------------------------
# Package managers
# ---------------------------------------------------------------------------

detect_package_manager() {
    if has brew; then echo brew
    elif has apt-get; then echo apt
    elif has dnf; then echo dnf
    elif has yum; then echo yum
    elif has pacman; then echo pacman
    elif has zypper; then echo zypper
    elif has apk; then echo apk
    else echo none
    fi
}

install_packages() {
    # Homebrew must not run with sudo; everything else needs admin rights.
    SUDO=""
    if [ "$PM" != brew ] && [ "$(id -u)" -ne 0 ]; then
        has sudo || fail "need admin rights to install $*, but sudo isn't available. Install them yourself and run this again."
        SUDO="sudo"
    fi

    case "$PM" in
        brew)   brew install "$@" ;;
        apt)    $SUDO apt-get update && $SUDO apt-get install -y --no-install-recommends "$@" ;;
        dnf)    $SUDO dnf install -y "$@" ;;
        yum)    $SUDO yum install -y epel-release || true
                $SUDO yum install -y "$@" ;;
        pacman) $SUDO pacman -S --needed --noconfirm "$@" ;;
        zypper) $SUDO zypper --non-interactive install "$@" ;;
        apk)    $SUDO apk add "$@" ;;
    esac
}

# ---------------------------------------------------------------------------
# macOS: Homebrew
# ---------------------------------------------------------------------------

install_homebrew() {
    say "Installing Homebrew. This can take several minutes."
    say "macOS may ask for your password (nothing shows while you type it)."
    # Ask for the password once up front, so Homebrew's installer can run
    # without stopping to ask its own questions.
    # shellcheck disable=SC2024  # the redirect is only for reading the password
    sudo -v </dev/tty || fail "Homebrew needs your Mac password, and your account must be an administrator."
    NONINTERACTIVE=1 /bin/bash -c "$(curl -fsSL "$HOMEBREW_INSTALL_URL")" \
        || fail "Homebrew didn't install. See the messages above, or install it from https://brew.sh"
    load_homebrew
    has brew || fail "Homebrew installed, but I can't find the brew command."
}

# Homebrew lives in /opt/homebrew on Apple Silicon Macs and /usr/local on Intel Macs.
homebrew_prefix() {
    for p in /opt/homebrew /usr/local; do
        if [ -x "$p/bin/brew" ]; then echo "$p"; return 0; fi
    done
    return 1
}

# Make brew usable for the rest of this script.
load_homebrew() {
    prefix=$(homebrew_prefix) || return 0
    eval "$("$prefix/bin/brew" shellenv)"
}

# Make sure new terminals can find Homebrew's programs (including fish,
# which anyclaude needs to run).
persist_homebrew_path() {
    prefix=$(homebrew_prefix) || return 0
    shell_name=$(basename "${SHELL:-zsh}")
    case "$shell_name" in
        zsh)  add_line "$HOME/.zprofile" "eval \"\$($prefix/bin/brew shellenv)\"" "Homebrew" ;;
        bash) add_line "$HOME/.bash_profile" "eval \"\$($prefix/bin/brew shellenv)\"" "Homebrew" ;;
        fish) fish -c "fish_add_path $prefix/bin" ;;
    esac
}

# ---------------------------------------------------------------------------
# PATH setup
# ---------------------------------------------------------------------------

# Append a line to a file, but only if it isn't already there.
add_line() {
    file=$1
    text=$2
    what=$3
    if ! grep -qsF "$text" "$file"; then
        printf '\n# Added by anyclaude installer\n%s\n' "$text" >>"$file"
        say "Added $what to your PATH in $file."
        NEED_NEW_TERMINAL=1
    fi
}

path_has_bin_dir() {
    case ":$PATH:" in
        *":$BIN_DIR:"*) return 0 ;;
        *) return 1 ;;
    esac
}

# Make sure ~/.local/bin is on the user's PATH so "anyclaude" can be found.
setup_path() {
    path_has_bin_dir && return 0

    shell_name=$(basename "${SHELL:-sh}")
    # shellcheck disable=SC2016  # $HOME and $PATH should stay literal in the rc file
    line='export PATH="$HOME/.local/bin:$PATH"'

    case "$shell_name" in
        fish)
            fish -c "fish_add_path $BIN_DIR"
            say "Added $BIN_DIR to your fish PATH."
            NEED_NEW_TERMINAL=1
            ;;
        zsh)
            add_line "$HOME/.zshrc" "$line" "$BIN_DIR"
            ;;
        bash)
            add_line "$HOME/.bashrc" "$line" "$BIN_DIR"
            # macOS Terminal opens bash as a login shell, which reads .bash_profile
            if [ "$(uname -s)" = Darwin ]; then
                add_line "$HOME/.bash_profile" "$line" "$BIN_DIR"
            fi
            ;;
        *)
            say "Add this folder to your PATH so the anyclaude command can be found:"
            say "  $BIN_DIR"
            NEED_NEW_TERMINAL=1
            ;;
    esac
}

finish() {
    say ""
    say "anyclaude is installed!"
    if [ "$NEED_NEW_TERMINAL" -eq 1 ]; then
        say "Open a new terminal, then run: anyclaude"
    else
        say "Run: anyclaude"
    fi
}

# ---------------------------------------------------------------------------
# Windows (Git Bash, MSYS2, Cygwin)
# ---------------------------------------------------------------------------

windows_flow() {
    say "It looks like you're running this on Windows."
    say "anyclaude needs a Linux-style system. Pick one:"
    say "  1) Stop, and rerun this installer inside WSL (recommended)"
    say "  2) Use Docker: run anyclaude and Claude Code inside a Docker container"
    say ""
    need_terminal

    while true; do
        printf 'Choose 1 or 2: '
        read -r win_choice </dev/tty
        case "$win_choice" in
            1) wsl_instructions; exit 0 ;;
            2) docker_flow; exit 0 ;;
            *) say "That's not an option, please try again." ;;
        esac
    done
}

wsl_instructions() {
    say ""
    say "To use WSL:"
    say "  1. Open PowerShell as Administrator and run:  wsl --install"
    say "  2. Restart your computer when it asks."
    say "  3. Open \"Ubuntu\" from the Start menu and create a username and password."
    say "  4. In that Ubuntu window, run the install command again:"
    say "     curl -fsSL $REPO_RAW/install.sh | sh"
}

docker_flow() {
    say ""

    # Step A: Docker isn't installed yet, so install Docker Desktop and stop.
    if ! has docker; then
        say "This will:"
        say "  - install Docker Desktop (using winget)"
        say ""
        say "Docker Desktop needs WSL 2 or Hyper-V, and may ask you to restart Windows."
        say ""
        has winget.exe || fail "winget isn't available. Install Docker Desktop from https://www.docker.com/products/docker-desktop/ then run this installer again."
        confirm
        winget.exe install -e --id Docker.DockerDesktop \
            --accept-package-agreements --accept-source-agreements \
            || fail "Docker Desktop didn't install. Try installing it from https://www.docker.com/products/docker-desktop/"
        say ""
        say "Docker Desktop is installed. Next:"
        say "  1. Start Docker Desktop from the Start menu (restart Windows first if it asked)."
        say "  2. Wait until it says Docker is running."
        say "  3. Open a new Git Bash window and run this installer again, then pick option 2."
        return 0
    fi

    # Step B: Docker is installed but not running.
    docker info >/dev/null 2>&1 \
        || fail "Docker is installed but not running. Start Docker Desktop, wait until it's ready, then run this again."

    # Step C: build the image and create the anyclaude command.
    win_apps=""
    if [ -n "${LOCALAPPDATA:-}" ] && has cygpath; then
        win_apps="$(cygpath -u "$LOCALAPPDATA")/Microsoft/WindowsApps"
    fi

    say "This will:"
    say "  - build a Docker image called \"anyclaude\" (with fish, jq, Claude Code and anyclaude)"
    say "  - create an anyclaude command for Git Bash in $BIN_DIR"
    if [ -d "$win_apps" ]; then
        say "  - create an anyclaude command for PowerShell and Command Prompt"
    fi
    path_has_bin_dir || say "  - add $BIN_DIR to your PATH"
    say ""
    confirm

    say "Building the anyclaude image. The first time takes a few minutes..."
    curl -fsSL "$DOCKERFILE_URL" | docker build -t anyclaude \
        --build-arg CACHEBUST="$(date +%s)" - \
        || fail "couldn't build the Docker image. See the messages above."

    # Git Bash command.
    # MSYS_NO_PATHCONV stops Git Bash from rewriting /workspace into a Windows path,
    # pwd -W gives the current folder as a Windows path Docker understands,
    # and winpty makes the interactive terminal work in Git Bash's window.
    mkdir -p "$BIN_DIR"
    cat >"$BIN_DIR/anyclaude" <<'WRAPPER'
#!/bin/sh
# Runs anyclaude inside its Docker container, with the current folder at /workspace.
W=""
if command -v winpty >/dev/null 2>&1; then W="winpty"; fi
MSYS_NO_PATHCONV=1 exec $W docker run -it --rm \
    -v "$(pwd -W):/workspace" -w /workspace \
    -v anyclaude-home:/root \
    anyclaude "$@"
WRAPPER
    chmod +x "$BIN_DIR/anyclaude"

    # PowerShell / Command Prompt command. This folder is on PATH by default.
    if [ -d "$win_apps" ]; then
        printf '@echo off\r\ndocker run -it --rm -v "%%cd%%:/workspace" -w /workspace -v anyclaude-home:/root anyclaude %%*\r\n' \
            >"$win_apps/anyclaude.cmd"
    fi

    setup_path
    finish
    say ""
    say "anyclaude opens a container in your current folder (shown inside as /workspace)."
    say "After setup, run claude inside it. Type exit to leave."
}

# ---------------------------------------------------------------------------
# Main
# ---------------------------------------------------------------------------

main() {
    say "anyclaude installer"
    say ""

    OS=$(uname -s)

    case "$OS" in
        MINGW*|MSYS*|CYGWIN*) windows_flow; exit 0 ;;
    esac

    # 1. Work out what's missing
    NEED_HOMEBREW=0
    if [ "$OS" = Darwin ]; then
        load_homebrew            # brew may be installed but not on PATH yet
        has brew || NEED_HOMEBREW=1
    fi

    MISSING=""
    for tool in fish jq curl; do
        has "$tool" || MISSING="$MISSING $tool"
    done
    MISSING=${MISSING# }

    if [ "$NEED_HOMEBREW" -eq 1 ]; then
        PM=brew
    else
        PM=$(detect_package_manager)
    fi

    if [ -n "$MISSING" ] && [ "$PM" = none ]; then
        fail "couldn't find a supported package manager. Please install these yourself, then run this again: $MISSING"
    fi

    # 2. Show the plan
    say "This will:"
    if [ "$NEED_HOMEBREW" -eq 1 ] && [ -n "$MISSING" ]; then
        say "  - install Homebrew, the macOS package manager (takes a few minutes, asks for your password)"
    fi
    if [ -n "$MISSING" ]; then
        say "  - install: $MISSING (using $PM)"
    else
        say "  - install nothing extra (fish, jq and curl are already installed)"
    fi
    say "  - download anyclaude to $BIN_DIR/anyclaude"
    path_has_bin_dir || say "  - add $BIN_DIR to your PATH"
    if ! has claude; then
        say ""
        say "Note: Claude Code isn't installed. anyclaude configures it, so you'll need it too."
    fi
    say ""

    # 3. Ask before doing anything
    confirm

    # 4. Install missing things
    if [ -n "$MISSING" ]; then
        if [ "$NEED_HOMEBREW" -eq 1 ]; then
            install_homebrew
        fi
        say "Installing $MISSING..."
        # shellcheck disable=SC2086  # word splitting is intended here
        install_packages $MISSING
        for tool in $MISSING; do
            has "$tool" || fail "$tool still isn't available after installing. Please install it yourself."
        done
    fi

    # 5. Download anyclaude
    say "Downloading anyclaude..."
    mkdir -p "$BIN_DIR"
    tmp=$(mktemp)
    if ! curl -fsSL "$SCRIPT_URL" -o "$tmp"; then
        rm -f "$tmp"
        fail "couldn't download anyclaude from $SCRIPT_URL"
    fi
    mv "$tmp" "$BIN_DIR/anyclaude"
    chmod +x "$BIN_DIR/anyclaude"

    # 6. Make the commands findable in new terminals
    if [ "$OS" = Darwin ]; then
        persist_homebrew_path
    fi
    setup_path

    # 7. Done
    finish
}

main "$@"
