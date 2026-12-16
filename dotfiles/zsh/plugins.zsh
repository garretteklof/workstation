# Starship
export STARSHIP_CONFIG="$HOME/.config/starship/config.toml"

if command -v starship >/dev/null 2>&1; then
  eval "$(starship init zsh)"
fi

# Autosuggestions
if [[ -r /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh ]]; then
  source /opt/homebrew/share/zsh-autosuggestions/zsh-autosuggestions.zsh
fi

# Syntax highlighting (load last)
if [[ -r /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh ]]; then
  source /opt/homebrew/share/zsh-syntax-highlighting/zsh-syntax-highlighting.zsh
fi
