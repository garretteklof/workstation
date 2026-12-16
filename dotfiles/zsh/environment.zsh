if [[ $OSTYPE == darwin* ]]; then
  path=(/opt/homebrew/bin /opt/homebrew/sbin $path)
  export EDITOR="zed --wait"
  export VISUAL="$EDITOR"
  export PNPM_HOME="$HOME/Library/pnpm"
  path=("$PNPM_HOME/bin" $path)
fi
path=("$HOME/.local/bin" $path)
typeset -U path

export MISE_ACTIVATE_AGGRESSIVE=1
if command -v mise >/dev/null 2>&1; then
  eval "$(mise activate zsh)"
fi
