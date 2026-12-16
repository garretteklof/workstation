alias tailscale="/Applications/Tailscale.app/Contents/MacOS/Tailscale"
alias showHiddenFiles="show_hidden_files"

# Toggle hidden files in Finder
show_hidden_files() {
  local bool=${1:?"Specify true/false"}

  if [[ "$bool" != true && "$bool" != false ]]; then
    echo "Specify true or false."
    return 1
  fi

  defaults write com.apple.finder AppleShowAllFiles -bool "$bool"
  killall Finder
}

# Open a remote Firebat project in Zed
zed@firebat() {
  local remote_path="${1:-$HOME/}"
  local remote_home="/home/grrhett"

  if [[ "$remote_path" == "$HOME"/* ]]; then
    remote_path="$remote_home/${remote_path#"$HOME"/}"
  elif [[ "$remote_path" == "~/"* ]]; then
    remote_path="$remote_home/${remote_path#\~/}"
  elif [[ "$remote_path" != /* ]]; then
    remote_path="$remote_home/$remote_path"
  fi

  command zed "ssh://grrhett@firebat$remote_path"
}

# Copy recent Herdr terminal output
clip() {
  if [[ -z "$HERDR_PANE_ID" ]]; then
    echo "Not running inside a Herdr pane."
    return 1
  fi

  herdr pane read "$HERDR_PANE_ID" \
    --source recent-unwrapped \
    --lines "${1:-500}" | pbcopy
}
