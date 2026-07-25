#!/usr/bin/env bash
set -euo pipefail

session="${CLAUDE_TMUX_SESSION:-tb321fu_claude_fable5_reviewer}"
claude_bin="${CLAUDE_BIN:-/home/romanov/.local/bin/claude}"
claude_model="${CLAUDE_MODEL:-claude-fable-5}"
repo_root="$(cd "$(dirname "${BASH_SOURCE[0]}")/../../../.." && pwd)"

usage() {
  cat <<EOF
Usage: $0 start|send|capture|status|stop [message]

Environment:
  CLAUDE_TMUX_SESSION  tmux session name, default: ${session}
  CLAUDE_BIN           Claude CLI path, default: ${claude_bin}
  CLAUDE_MODEL         Claude model, default: ${claude_model}
EOF
}

need_tmux() {
  command -v tmux >/dev/null 2>&1 || {
    echo "tmux is not available" >&2
    exit 127
  }
}

need_claude() {
  [ -x "${claude_bin}" ] || {
    echo "Claude binary is not executable: ${claude_bin}" >&2
    exit 127
  }
}

session_exists() {
  tmux has-session -t "${session}" >/dev/null 2>&1
}

cmd="${1:-}"
case "${cmd}" in
  start)
    need_tmux
    need_claude
    if session_exists; then
      echo "Claude reviewer session already running: ${session}"
      exit 0
    fi
    printf -v claude_cmd '%q --model %q' "${claude_bin}" "${claude_model}"
    tmux new-session -d -s "${session}" -c "${repo_root}" \
      "${claude_cmd}"
    echo "Claude reviewer session started: ${session}"
    echo "Claude reviewer model: ${claude_model}"
    ;;

  send)
    shift || true
    need_tmux
    if ! session_exists; then
      echo "Claude reviewer session is not running: ${session}" >&2
      exit 1
    fi
    if [ "$#" -gt 0 ]; then
      message="$*"
    else
      message="$(cat)"
    fi
    readonly_prefix=$'Read-only advisory review for TB321FU LineageOS bring-up.\nDo not edit files. Do not run adb, fastboot, repo, build, flash, or device commands. Only inspect files and return concise findings.\n\n'
    tmpfile="$(mktemp)"
    trap 'rm -f "${tmpfile}"' EXIT
    printf '%s%s\n' "${readonly_prefix}" "${message}" > "${tmpfile}"
    tmux load-buffer -b tb321fu_claude_prompt "${tmpfile}"
    tmux paste-buffer -b tb321fu_claude_prompt -t "${session}"
    tmux send-keys -t "${session}" Enter
    echo "Prompt sent to Claude reviewer session: ${session}"
    ;;

  capture)
    need_tmux
    if ! session_exists; then
      echo "Claude reviewer session is not running: ${session}" >&2
      exit 1
    fi
    tmux capture-pane -p -S "${CLAUDE_CAPTURE_START:--2000}" -t "${session}"
    ;;

  status)
    need_tmux
    if session_exists; then
      echo "running: ${session}"
      echo "configured_model: ${claude_model}"
    else
      echo "not running: ${session}"
      echo "configured_model: ${claude_model}"
    fi
    ;;

  stop)
    need_tmux
    if session_exists; then
      tmux kill-session -t "${session}"
      echo "Claude reviewer session stopped: ${session}"
    else
      echo "Claude reviewer session not running: ${session}"
    fi
    ;;

  ""|-h|--help|help)
    usage
    ;;

  *)
    usage >&2
    exit 2
    ;;
esac
