# Kill processes listening on a port
kill_port() {
  local port=${1:?"Port was not specified."}
  local -a pids

  pids=("${(@f)$(lsof -ti:"$port")}")

  if [[ -n "${pids[1]}" ]]; then
    kill "${pids[@]}"
  else
    echo "No processes found on port $port."
  fi
}

# Keyboard shortcut reference
keys() {
  cat <<'EOF'
  COMMAND-LINE EDITING
  ────────────────────────────────────
  Ctrl + A       Beginning of command
  Ctrl + E       End of command
  Option + ←     Backward one word
  Option + →     Forward one word
  Ctrl + W       Delete previous word
  Ctrl + K       Delete to end of line
  Ctrl + U       Delete to beginning
  Ctrl + R       Search command history
  Cmd + V        Paste (Ghostty)

  HERDR
  ────────────────────────────────────
  Ctrl + B, C    New tab
  Ctrl + B, V    Split pane right
  Ctrl + B, W    Navigate workspaces
  Ctrl + B, Q    Detach (keep running)
  Ctrl + B, ?    Show all Herdr shortcuts
EOF
}
