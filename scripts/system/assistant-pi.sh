#!/usr/bin/env bash
set -euo pipefail

session_dir="${XDG_STATE_HOME:-$HOME/.local/state}/clavis/assistant/sessions"
workspace_dir="${XDG_DATA_HOME:-$HOME/.local/share}/clavis/assistant-workspace"
script_dir="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)"
umask 077
python3 "$script_dir/assistant-history.py" --prepare
cd -- "$workspace_dir"

# Niri's login environment may not include Node or Pi from NVM.
if ! command -v pi >/dev/null 2>&1; then
    export PATH="$HOME/.local/bin:$PATH"
fi
nvm_dir="${NVM_DIR:-$HOME/.nvm}"
if ! command -v pi >/dev/null 2>&1 && [[ -s "$nvm_dir/nvm.sh" ]]; then
    export NVM_DIR="$nvm_dir"
    # NVM uses optional unset variables during initialization.
    set +u
    source "$NVM_DIR/nvm.sh" --no-use
    nvm use --silent default >&2 || true
    set -u
fi
if ! command -v pi >/dev/null 2>&1; then
    printf '%s\n' 'Pi executable not found. Check PATH or the NVM default alias.' >&2
    exit 127
fi

export PI_TELEMETRY=0
args=(--offline --mode rpc --session-dir "$session_dir"
      --no-extensions --no-skills --no-prompt-templates --no-context-files --no-approve
      --extension "$script_dir/assistant-permissions.ts"
      --tools read,grep,find,ls,bash,edit,write
      --append-system-prompt 'You are a Linux desktop assistant. Reply concisely in the user’s language. The panel manages permission for shell commands and file edits. A denial applies only to the specific operation. Leave retrying that operation to the user. Continue with independent steps as needed, and keep their permission requests separate.')
case "${1:-}" in
    --session)
        target=$(python3 "$script_dir/assistant-history.py" --resolve "${2:?Missing session path}")
        args+=(--session "$target")
        ;;
    --fresh)
        if [[ $# -eq 3 ]]; then
            args+=(--provider "$2" --model "$3")
        fi
        ;;
    *) args+=(--continue) ;;
esac
exec pi "${args[@]}"
