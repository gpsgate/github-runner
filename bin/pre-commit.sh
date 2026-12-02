#!/bin/sh

# Install pre-commit, the hook environments of a configuration and csharpier, where gpsgate's CI caches them.

set -eu
# shellcheck disable=SC3040 # now part of POSIX, but not everywhere yet!
if set -o | grep -q 'pipefail'; then set -o pipefail; fi

# Version of pre-commit to install
: "${PRE_COMMIT_VERSION:=4.6.0}"

# Python version in the tool cache to install pre-commit into, a prefix picks the newest
: "${PRE_COMMIT_PYTHON_VERSION:=3.12}"

# Tool cache root, as setup-python sees it
: "${PRE_COMMIT_TOOL_CACHE:="${RUNNER_TOOL_CACHE:-"${AGENT_TOOLSDIRECTORY:-"/opt/hostedtoolcache"}"}"}"

# Version of csharpier to install, empty to skip
: "${PRE_COMMIT_CSHARPIER_VERSION=1.2.5}"

# Where the csharpier hook looks for its versions
: "${PRE_COMMIT_CSHARPIER_DIR:="$HOME/.dotnet/pre-commit/csharpier"}"

# Log level: 0=error, 1=warn, 2=info, 3=debug, 4=trace
: "${PRE_COMMIT_VERBOSE:=1}"


usage() {
  # Help is built from the comments after each getopts case.
  echo "$0 installs pre-commit and the hooks of the configuration file given as argument" && \
    grep "[[:space:]].)[[:space:]][[:space:]]*#" "$0" |
    sed 's/#//' |
    sed -E 's/([a-zA-Z-])\)/-\1/'
  printf \\nEnvironment:\\n
  set | grep '^PRE_COMMIT_' | sed 's/^PRE_COMMIT_/    PRE_COMMIT_/g'
  exit "${1:-0}"
}

while getopts ":c:p:vh-" opt; do
  case "$opt" in
    c) # Version of csharpier to install, empty to skip
      PRE_COMMIT_CSHARPIER_VERSION=$OPTARG;;
    p) # Python version in the tool cache to use
      PRE_COMMIT_PYTHON_VERSION=$OPTARG;;
    v) # Increase verbosity each time repeated
      PRE_COMMIT_VERBOSE=$(( PRE_COMMIT_VERBOSE + 1 ));;
    h) # Show this help
      usage 0;;
    -) # End of options, the configuration file follows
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
trace() { [ "$PRE_COMMIT_VERBOSE" -ge 4 ] && _log TRC "$@" || true; }
debug() { [ "$PRE_COMMIT_VERBOSE" -ge 3 ] && _log DBG "$@" || true; }
info()  { [ "$PRE_COMMIT_VERBOSE" -ge 2 ] && _log NFO "$@" || true; }
warn()  { [ "$PRE_COMMIT_VERBOSE" -ge 1 ] && _log WRN "$@" || true; }
error() { _log ERR "$@"; exit 1; }


silent() { "$@" >/dev/null 2>&1 </dev/null; }


cleanup() { rm -rf "${TMPDIR_PC:-}"; }


# Print the bin directory of the newest tool cache Python matching the version setting.
python_bindir() {
  find "$PRE_COMMIT_TOOL_CACHE/Python" -mindepth 1 -maxdepth 1 -type d \
      \( -name "$PRE_COMMIT_PYTHON_VERSION" -o -name "$PRE_COMMIT_PYTHON_VERSION.*" \) |
    sort -V |
    tail -n 1 |
    sed 's,$,/x64/bin,'
}


main() {
  [ "$#" -ge 1 ] || usage 1
  [ -f "$1" ] || error "No configuration file at %s" "$1"
  silent command -v git || error "git command not found"
  if [ -n "$PRE_COMMIT_CSHARPIER_VERSION" ]; then
    silent command -v dotnet || error "dotnet command not found"
  fi

  _m_bin=$(python_bindir)
  [ -x "$_m_bin/python" ] || error "No Python %s in %s" "$PRE_COMMIT_PYTHON_VERSION" "$PRE_COMMIT_TOOL_CACHE"

  # Into the tool cache Python, as "python -m pip install" does after setup-python.
  info "Installing pre-commit %s with %s" "$PRE_COMMIT_VERSION" "$_m_bin/python"
  "$_m_bin/python" -m pip install --no-cache-dir --disable-pip-version-check "pre-commit==$PRE_COMMIT_VERSION" >&2

  # install-hooks needs a git repository holding the configuration.
  TMPDIR_PC=$(mktemp -d)
  trap cleanup EXIT
  cp "$1" "$TMPDIR_PC/.pre-commit-config.yaml"
  git -C "$TMPDIR_PC" init -q
  info "Installing hook environments from %s" "$1"
  (
    cd "$TMPDIR_PC"
    PATH=$_m_bin:$PATH pre-commit install-hooks >&2
  )

  if [ -n "$PRE_COMMIT_CSHARPIER_VERSION" ]; then
    info "Installing csharpier %s" "$PRE_COMMIT_CSHARPIER_VERSION"
    dotnet tool install csharpier \
      --version "$PRE_COMMIT_CSHARPIER_VERSION" \
      --tool-path "$PRE_COMMIT_CSHARPIER_DIR/$PRE_COMMIT_CSHARPIER_VERSION" >&2
  fi
  unset _m_bin
}


main "$@"
