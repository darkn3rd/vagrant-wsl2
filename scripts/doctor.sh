#!/bin/sh
#
# doctor.sh - check the tools and setup for working on vagrant-wsl2 on macOS or
# Linux. doctor.ps1 is the one for Windows, where the plugin runs.
#
#   sh scripts/doctor.sh
#   NO_COLOR=1 sh scripts/doctor.sh      # plain output
#
# Changes nothing. Exit status is 1 if a check fails; warnings don't fail it.

NAME=vagrant-wsl2
REPO=$(cd "$(dirname "$0")/.." && pwd)

# `mise run` puts mise's tools on PATH itself. The doctor task passes the PATH
# from before that, to check what your own shell finds.
PATH=${DOCTOR_CALLER_PATH:-$PATH}
export PATH

errors=0 warnings=0
green='' red='' yellow='' cyan='' reset=''
if [ -t 1 ] && [ -z "${NO_COLOR:-}" ] && [ "${TERM:-}" != dumb ]; then
  green=$(printf '\033[32m') red=$(printf '\033[31m') yellow=$(printf '\033[33m')
  cyan=$(printf '\033[36m') reset=$(printf '\033[0m')
fi

section() { printf '\n%s=== %s ===%s\n' "$cyan" "$1" "$reset"; }
ok() { printf '  %s[OK]%s %s\n' "$green" "$reset" "$1"; }
note() { printf '  %s\n' "$1"; }
hint() { [ -z "$1" ] || printf '%s\n' "$1" | sed 's/^/         /'; }
warn() {
  printf '  %s[WARN]%s %s\n' "$yellow" "$reset" "$1"
  hint "${2:-}"
  warnings=$((warnings + 1))
}
fail() {
  printf '  %s[FAIL]%s %s\n' "$red" "$reset" "$1"
  hint "${2:-}"
  errors=$((errors + 1))
}
have() { command -v "$1" >/dev/null 2>&1; }

# mise with this checkout's mise.toml
repo_mise() { (cd "$REPO" && mise "$@"); }
in_mise() { have mise && repo_mise which "$1" >/dev/null 2>&1; }

# missing LEVEL MESSAGE HINT TOOL: when mise has the tool, only its activation
# is missing, and `mise run` works without that
missing() {
  if in_mise "$4"; then
    warn "$2, but mise has $4" "Activate mise (see above), or use the mise tasks"
  else
    "$1" "$2" "$3"
  fi
}

check_platform() {
  section Platform
  if grep -qi microsoft /proc/version 2>/dev/null; then
    warn 'This is a WSL distro' "The plugin needs Vagrant in Windows, not in a distro. In PowerShell, run:
powershell -ExecutionPolicy Bypass -File scripts/doctor.ps1"
  else
    ok "$(uname -s) $(uname -m)"
    note 'The plugin only runs machines on Windows. Here you can test, build and release it.'
  fi
}

activate_hint() {
  shell=$(basename "${SHELL:-sh}")
  # Printed as a command to copy, so nothing should expand here
  # shellcheck disable=SC2016,SC2088
  case "$shell" in
    zsh) line='eval "$(mise activate zsh)"' file='~/.zshrc' ;;
    bash)
      line='eval "$(mise activate bash)"' file='~/.bashrc'
      # Terminals on macOS open login shells, which don't read .bashrc
      [ "$(uname -s)" != Darwin ] || file='~/.bash_profile'
      ;;
    fish) line='mise activate fish | source' file='~/.config/fish/config.fish' ;;
    *) printf 'See https://mise.jdx.dev/getting-started.html'; return ;;
  esac
  printf "Run this, then open a new terminal:\necho '%s' >> %s\nOr use the mise tasks, which work without it: mise run test" "$line" "$file"
}

check_mise() {
  section 'mise (optional)'
  if ! have mise; then
    note 'Not installed. It can install the tools below: https://mise.jdx.dev'
    return
  fi
  shims=${MISE_SHIMS_DIR:-${MISE_DATA_DIR:-${XDG_DATA_HOME:-$HOME/.local/share}/mise}/shims}
  case ":$PATH:" in *":$shims:"* | *":$shims/:"*) on_path=1 ;; *) on_path='' ;; esac
  if [ -n "${MISE_SHELL:-}" ]; then
    ok "mise is activated ($MISE_SHELL)"
  elif [ -n "$on_path" ]; then
    ok 'mise is activated (shims on PATH)'
  else
    warn "mise is installed but not activated, so your shell doesn't use its tools" "$(activate_hint)"
  fi

  # mise also writes harmless warnings to stderr, so only read that on failure
  if ! output=$(repo_mise ls --current --missing --no-header 2>/dev/null); then
    output=$(repo_mise ls --current --missing --no-header 2>&1)
    case "$output" in
      *trust*) warn "mise doesn't trust this checkout's mise.toml yet" "Read it, then run: mise trust" ;;
      *) warn 'mise could not read its configuration' "$output" ;;
    esac
  elif [ -n "$output" ]; then
    warn "mise tools are not installed: $(printf '%s\n' "$output" | awk '{print $1}' | paste -sd ' ' -)" 'mise install'
  else
    ok 'the tools in mise.toml are installed'
  fi
}

check_development() {
  section Development
  if ! have ruby; then
    missing fail 'ruby is not on PATH' "Install Ruby 3.0 or later, for example with: mise install" ruby
  elif ! ruby -e 'exit RUBY_VERSION.to_i >= 3'; then
    missing fail "Ruby $(ruby -e 'print RUBY_VERSION') at $(command -v ruby) is too old" \
      "Install Ruby 3.0 or later, for example with: mise install" ruby
  else
    ok "Ruby $(ruby -e 'print RUBY_VERSION') ($(command -v ruby))"
    if ruby -e 'require "minitest"; require "rake"' >/dev/null 2>&1 && have rake; then
      ok 'minitest and rake'
    else
      fail 'minitest or rake is missing (unit tests)' 'gem install minitest rake'
    fi
  fi
  if have make; then ok make; else warn 'make is not on PATH' 'Install it with your package manager.'; fi
  # Only needed to install the gem, and it can't run a machine here
  if have vagrant; then ok "$(vagrant --version 2>/dev/null)"; else note 'Vagrant is not installed; only make install needs it here.'; fi
}

check_release() {
  section Releases
  for tool in git bash curl; do
    if have $tool; then ok $tool; else fail "$tool is not on PATH (make release)" 'Install it with your package manager.'; fi
  done
  if have git && ! git -C "$REPO" remote get-url origin >/dev/null 2>&1; then
    warn 'this checkout has no origin remote' "git remote add origin https://github.com/darkn3rd/$NAME.git"
  fi
  if ! have gh; then
    missing warn 'gh is not on PATH (make github-release)' 'Install the GitHub CLI: https://cli.github.com' gh
  elif gh auth token >/dev/null 2>&1; then
    ok 'gh, with a GitHub login'
  else
    warn 'gh has no GitHub login (make github-release)' 'gh auth login'
  fi
  # Only whether there is a file: it holds an API key
  if [ -n "${GEM_HOST_API_KEY:-}" ] || [ -f "$HOME/.gem/credentials" ] ||
    [ -f "${XDG_DATA_HOME:-$HOME/.local/share}/gem/credentials" ]; then
    ok 'RubyGems credentials'
  else
    note 'No RubyGems login. Only make publish and make release-manual need one: gem signin'
  fi
}

printf 'Checking this computer for %s\n' "$NAME"
check_platform
check_mise
check_development
check_release
printf '\n%s error(s), %s warning(s)\n' "$errors" "$warnings"
[ "$errors" -eq 0 ]
