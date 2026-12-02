#!/bin/sh

# Install a .NET SDK where setup-dotnet looks for it on Linux, so the action skips its download.

set -eu
# shellcheck disable=SC3040 # now part of POSIX, but not everywhere yet!
if set -o | grep -q 'pipefail'; then set -o pipefail; fi

# SDK channel to install, e.g. 10.0
: "${DOTNET_INSTALL_CHANNEL:=10.0}"

# Installation directory, the default of setup-dotnet on Linux
: "${DOTNET_INSTALL_DIR:=/usr/share/dotnet}"

# Owner of the installation directory, so setup-dotnet can add SDKs without sudo; empty to keep root
: "${DOTNET_INSTALL_USER=runner}"

# Where to link the dotnet binary, empty to skip
: "${DOTNET_INSTALL_LINK=/usr/bin/dotnet}"

# Release of dotnet/install-scripts to install with, bump together with the SHA-256
: "${DOTNET_INSTALL_RELEASE:=v2026.07.21}"

# SHA-256 of the installation script, empty to skip the check
: "${DOTNET_INSTALL_SHA256=082f7685e156738a1b2e2ed8381a621870d4ce8e8c59278034556f05c186eb2e}"

# Installation script
: "${DOTNET_INSTALL_SCRIPT:="https://raw.githubusercontent.com/dotnet/install-scripts/$DOTNET_INSTALL_RELEASE/src/dotnet-install.sh"}"

# Log level: 0=error, 1=warn, 2=info, 3=debug, 4=trace
: "${DOTNET_INSTALL_VERBOSE:=1}"


usage() {
  # Help is built from the comments after each getopts case.
  echo "$0 installs a .NET SDK for setup-dotnet to find" && \
    grep "[[:space:]].)[[:space:]][[:space:]]*#" "$0" |
    sed 's/#//' |
    sed -E 's/([a-zA-Z-])\)/-\1/'
  printf \\nEnvironment:\\n
  set | grep '^DOTNET_INSTALL_' | sed 's/^DOTNET_INSTALL_/    DOTNET_INSTALL_/g'
  exit "${1:-0}"
}

while getopts ":c:d:u:vh-" opt; do
  case "$opt" in
    c) # SDK channel to install, e.g. 10.0
      DOTNET_INSTALL_CHANNEL=$OPTARG;;
    d) # Installation directory
      DOTNET_INSTALL_DIR=$OPTARG;;
    u) # Owner of the installation directory, empty to keep root
      DOTNET_INSTALL_USER=$OPTARG;;
    v) # Increase verbosity each time repeated
      DOTNET_INSTALL_VERBOSE=$(( DOTNET_INSTALL_VERBOSE + 1 ));;
    h) # Show this help
      usage 0;;
    -) # End of options
      break;;
    *)
      usage 1;;
  esac
done
shift $((OPTIND -1))


# Poor man's logging on stderr: _log TAG FORMAT [ARG...]
_log() {
  printf '[%s] [%s] [%s] ' \
    "$(basename "$0")" \
    "${1:-LOG}" \
    "$(date +'%Y%m%d-%H%M%S')" \
    >&2
  shift
  _log_fmt="$1"
  shift
  # shellcheck disable=SC2059 # the format string comes from the caller
  printf "${_log_fmt}\n" "$@" >&2
  unset _log_fmt
}
trace() { [ "$DOTNET_INSTALL_VERBOSE" -ge 4 ] && _log TRC "$@" || true; }
debug() { [ "$DOTNET_INSTALL_VERBOSE" -ge 3 ] && _log DBG "$@" || true; }
info()  { [ "$DOTNET_INSTALL_VERBOSE" -ge 2 ] && _log NFO "$@" || true; }
warn()  { [ "$DOTNET_INSTALL_VERBOSE" -ge 1 ] && _log WRN "$@" || true; }
error() { _log ERR "$@"; exit 1; }


silent() { "$@" >/dev/null 2>&1 </dev/null; }


cleanup() { rm -f "${TMPFILE:-}"; }


main() {
  silent command -v curl || error "curl command not found"
  silent command -v bash || error "bash command not found"
  silent command -v sha256sum || error "sha256sum command not found"

  TMPFILE=$(mktemp)
  trap cleanup EXIT
  debug "Downloading %s" "$DOTNET_INSTALL_SCRIPT"
  curl -fsSL -o "$TMPFILE" "$DOTNET_INSTALL_SCRIPT"
  if [ -n "$DOTNET_INSTALL_SHA256" ]; then
    printf '%s  %s\n' "$DOTNET_INSTALL_SHA256" "$TMPFILE" | sha256sum -c - >/dev/null ||
      error "SHA-256 mismatch for %s" "$DOTNET_INSTALL_SCRIPT"
    debug "Verified SHA-256 of %s" "$DOTNET_INSTALL_SCRIPT"
  else
    warn "Running %s unverified" "$DOTNET_INSTALL_SCRIPT"
  fi

  info "Installing .NET SDK %s to %s" "$DOTNET_INSTALL_CHANNEL" "$DOTNET_INSTALL_DIR"
  bash "$TMPFILE" \
    --channel "$DOTNET_INSTALL_CHANNEL" \
    --install-dir "$DOTNET_INSTALL_DIR" \
    --no-path >&2

  if [ -n "$DOTNET_INSTALL_LINK" ]; then
    ln -sf "$DOTNET_INSTALL_DIR/dotnet" "$DOTNET_INSTALL_LINK"
    debug "Linked %s to %s" "$DOTNET_INSTALL_LINK" "$DOTNET_INSTALL_DIR/dotnet"
  fi
  if [ -n "$DOTNET_INSTALL_USER" ]; then
    chown -R "$DOTNET_INSTALL_USER" "$DOTNET_INSTALL_DIR"
    debug "Changed ownership of %s to %s" "$DOTNET_INSTALL_DIR" "$DOTNET_INSTALL_USER"
  fi

  "$DOTNET_INSTALL_DIR/dotnet" --list-sdks | grep -q "^$DOTNET_INSTALL_CHANNEL\." ||
    error "No .NET SDK %s found after installation" "$DOTNET_INSTALL_CHANNEL"
  info "Installed .NET SDK %s" "$("$DOTNET_INSTALL_DIR/dotnet" --version)"
}


main "$@"
