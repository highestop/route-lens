#!/bin/bash
# Install or uninstall RouteLens standalone CLI tools (`net-env` and `trace-domain`).
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
BIN_DIR="${HOME}/.local/bin"
ACTION="install"
MARKER_BEGIN="# >>> RouteLens CLI >>>"
MARKER_END="# <<< RouteLens CLI <<<"

usage() {
    cat <<'EOF'
Usage: ./tools/install.sh [options]

Inject `net-env` and `trace-domain` into your local shell environment via symlinks.

Options:
  --dir <path>   Target bin directory (default: ~/.local/bin)
  --uninstall    Remove installed symlinks and shell PATH block
  -h, --help     Show this help message
EOF
}

while [[ $# -gt 0 ]]; do
    case "$1" in
        --dir)
            [[ $# -ge 2 ]] || { echo "Error: --dir requires a path" >&2; exit 1; }
            BIN_DIR="$2"
            shift 2
            ;;
        --uninstall)
            ACTION="uninstall"
            shift
            ;;
        -h|--help)
            usage
            exit 0
            ;;
        *)
            echo "Unknown option: $1" >&2
            usage >&2
            exit 1
            ;;
    esac
done

detect_rc_file() {
    local shell_name
    shell_name="$(basename "${SHELL:-/bin/zsh}")"
    case "$shell_name" in
        zsh)  echo "${HOME}/.zshrc" ;;
        bash)
            if [[ -f "${HOME}/.bash_profile" ]]; then
                echo "${HOME}/.bash_profile"
            else
                echo "${HOME}/.bashrc"
            fi
            ;;
        *)    echo "${HOME}/.profile" ;;
    esac
}

remove_path_block() {
    local rc_file="$1"
    [[ -f "$rc_file" ]] || return 0
    if grep -qF "$MARKER_BEGIN" "$rc_file"; then
        python3 - "$rc_file" "$MARKER_BEGIN" "$MARKER_END" <<'PY'
import pathlib, sys
p = pathlib.Path(sys.argv[1])
begin, end = sys.argv[2], sys.argv[3]
lines = p.read_text(encoding="utf-8", errors="ignore").splitlines(keepends=True)
out = []
skip = False
for line in lines:
    if begin in line:
        skip = True
        continue
    if skip and end in line:
        skip = False
        continue
    if not skip:
        out.append(line)
p.write_text("".join(out), encoding="utf-8")
PY
        echo "Removed RouteLens PATH block from ${rc_file/#$HOME/~}"
    fi
}

RC_FILE="$(detect_rc_file)"

if [[ "$ACTION" == "uninstall" ]]; then
    for tool in net-env trace-domain; do
        target="${BIN_DIR}/${tool}"
        if [[ -L "$target" ]]; then
            link_dest="$(readlink "$target" || true)"
            if [[ "$link_dest" == "${SCRIPT_DIR}/${tool}" ]]; then
                rm -f "$target"
                echo "Removed ${target/#$HOME/~}"
            else
                echo "Skipped ${target/#$HOME/~} (points to ${link_dest}, not RouteLens)"
            fi
        fi
    done
    remove_path_block "$RC_FILE"
    echo "Uninstall complete."
    exit 0
fi

# Ensure executables are marked executable
chmod +x "${SCRIPT_DIR}/net-env" "${SCRIPT_DIR}/trace-domain"

# Create target bin directory and symlinks
mkdir -p "$BIN_DIR"
for tool in net-env trace-domain; do
    ln -sf "${SCRIPT_DIR}/${tool}" "${BIN_DIR}/${tool}"
    echo "Linked ${BIN_DIR/#$HOME/~}/${tool} -> ${SCRIPT_DIR/#$HOME/~}/${tool}"
done

# Ensure BIN_DIR is exported in shell rc file (idempotent)
PATH_NEEDED=1
case ":${PATH}:" in
    *":${BIN_DIR}:"*) PATH_NEEDED=0 ;;
esac

if [[ "$PATH_NEEDED" -eq 1 ]]; then
    touch "$RC_FILE"
    if ! grep -qF "$MARKER_BEGIN" "$RC_FILE"; then
        quoted_bin_dir="$(printf '%q' "$BIN_DIR")"
        {
            echo ""
            echo "$MARKER_BEGIN"
            echo "export PATH=${quoted_bin_dir}:\"\$PATH\""
            echo "$MARKER_END"
        } >> "$RC_FILE"
        echo "Added ${BIN_DIR/#$HOME/~} to PATH in ${RC_FILE/#$HOME/~}"
    else
        echo "PATH block already configured in ${RC_FILE/#$HOME/~}"
    fi
fi

# Verify installed commands
"${BIN_DIR}/net-env" --help >/dev/null
"${BIN_DIR}/trace-domain" --help >/dev/null

echo ""
echo "Installation verified:"
echo "  - net-env      (${BIN_DIR/#$HOME/~}/net-env)"
echo "  - trace-domain (${BIN_DIR/#$HOME/~}/trace-domain)"
if [[ "$PATH_NEEDED" -eq 1 ]]; then
    echo ""
    echo "Run \`source ${RC_FILE/#$HOME/~}\` or open a new terminal to use them anywhere."
fi
