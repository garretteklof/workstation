# Capture explicit interactive installs; leave other brew commands untouched.
brew() {
  if [[ "$1" != install ]]; then
    command brew "$@"
    return $?
  fi

  local executable="$(whence -p brew)"
  if [[ -z "$executable" ]]; then
    print -u2 'Homebrew executable not found.'
    return 127
  fi
  local helper="$WORKSTATION_ZSH_DIR/homebrew/capture.ts"
  if ! command -v bun >/dev/null 2>&1; then
    print -u2 'Bun is required for managed installs. Use command brew to bypass capture.'
    return 127
  fi
  command bun "$helper" "$executable" "$@"
}
