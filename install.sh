#!/usr/bin/env bash
set -euo pipefail

source_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
if [[ ! -f "$source_dir/shell.qml" || ! -f "$source_dir/core/CMakeLists.txt" ]]; then
    printf '%s\n' 'Extract the release or clone the repository before running this installer.' >&2
    exit 1
fi
for program in cmake c++ pkg-config qs; do
    if ! command -v "$program" >/dev/null; then
        printf 'Missing dependency: %s\n' "$program" >&2
        exit 1
    fi
done

build_dir="${CLAVIS_BUILD_DIR:-$source_dir/core/build}"
mkdir -p -- "$build_dir"
build_dir=$(cd -- "$build_dir" && pwd)
cmake -S "$source_dir/core" -B "$build_dir" -DCMAKE_BUILD_TYPE=Release -DBUILD_TESTING=OFF
cmake --build "$build_dir" --parallel "${CLAVIS_BUILD_JOBS:-4}"

bin_dir="${CLAVIS_BIN_DIR:-$HOME/.local/bin}"
install -d "$bin_dir"
{
    printf '#!/usr/bin/env bash\n'
    printf 'export CLAVIS_SHELL_DIR=%q\n' "$source_dir"
    printf 'export CLAVIS_BUILD_DIR=%q\n' "$build_dir"
    printf '%s\n' 'export CLAVIS_KEY="$CLAVIS_BUILD_DIR/bin/key"'
    printf '%s\n' 'export PATH="$CLAVIS_BUILD_DIR/bin:$PATH"'
    printf '%s\n' 'export QML2_IMPORT_PATH="$CLAVIS_BUILD_DIR${QML2_IMPORT_PATH:+:$QML2_IMPORT_PATH}"'
    printf '%s\n' 'export LD_LIBRARY_PATH="$CLAVIS_BUILD_DIR/plugin/m3shapes${LD_LIBRARY_PATH:+:$LD_LIBRARY_PATH}"'
    printf '%s\n' 'export QS_CONFIG_PATH="$CLAVIS_SHELL_DIR"'
    printf '%s\n' 'exec qs "$@"'
} > "$bin_dir/clavis-shell"
chmod 755 "$bin_dir/clavis-shell"
printf 'Launcher installed: %s\nKeep the project at %s while using this launcher.\n' "$bin_dir/clavis-shell" "$source_dir"
printf 'Run %q to start Clavis.\n' "$bin_dir/clavis-shell"
