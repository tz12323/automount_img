#!/bin/sh

set -Eeuo pipefail

SCRIPT_NAME="mount-sysroot-img.sh"
INSTALL_DIR="${HOME}/.local/bin"

SOURCE_DIR="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
SOURCE="${SOURCE_DIR}/${SCRIPT_NAME}"
TARGET="${INSTALL_DIR}/${SCRIPT_NAME}"

log() {
    echo "[INFO] $*"
}

warn() {
    echo "[WARN] $*" >&2
}

die() {
    echo "[ERROR] $*" >&2
    exit 1
}

# Install executable
[[ -f "$SOURCE" ]] || die "Source script not found: $SOURCE"

mkdir -p "$INSTALL_DIR"
install -m 755 "$SOURCE" "$TARGET"

log "Installed: $TARGET"

# Add PATH to shell configuration
add_path() {
    local file="$1"
    local line="$2"

    mkdir -p "$(dirname "$file")"
    touch "$file"

    if ! grep -Fqx "$line" "$file"; then
        {
            echo
            echo "# User local binaries"
            echo "$line"
        } >> "$file"

        log "Updated: $file"
    else
        log "Already configured: $file"
    fi
}

# POSIX-compatible PATH export
add_path "$HOME/.profile" \
    'export PATH="$HOME/.local/bin:$PATH"'

# Bash
add_path "$HOME/.bashrc" \
    'export PATH="$HOME/.local/bin:$PATH"'

# Zsh
add_path "$HOME/.zshrc" \
    'export PATH="$HOME/.local/bin:$PATH"'

# Fish
FISH_CONFIG="$HOME/.config/fish/config.fish"
FISH_LINE='fish_add_path "$HOME/.local/bin"'

mkdir -p "$(dirname "$FISH_CONFIG")"
touch "$FISH_CONFIG"

if ! grep -Fqx "$FISH_LINE" "$FISH_CONFIG"; then
    {
        echo
        echo "# User local binaries"
        echo "$FISH_LINE"
    } >> "$FISH_CONFIG"

    log "Updated: $FISH_CONFIG"
else
    log "Already configured: $FISH_CONFIG"
fi

# Verify installation
echo
log "Installation completed!"
echo
echo "Executable:"
echo "  $TARGET"
echo
echo "Supported shells:"
echo "  Bash"
echo "  Zsh"
echo "  Fish"
echo "  POSIX sh (via ~/.profile)"
echo
echo "Current shell: ${SHELL:-unknown}"
echo "Current PATH:"

case ":$PATH:" in
    *":$INSTALL_DIR:"*)
        echo "  $INSTALL_DIR [available]"
        ;;
    *)
        echo "  $INSTALL_DIR [not active in current session]"
        ;;
esac

echo
echo "Usage:"
echo "  mount-sysroot-img.sh rootfs.img"
echo "  mount-sysroot-img.sh rootfs.img --rw"
echo "  mount-sysroot-img.sh rootfs.img -p 2"
echo "  mount-sysroot-img.sh --umount"

echo
echo "Reload your shell configuration or open a new terminal."
