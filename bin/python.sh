#!/bin/sh

# Install a Python release from actions/python-versions into the runner tool cache, where setup-python finds it.

set -eu
# shellcheck disable=SC3040 # now part of POSIX, but not everywhere yet!
if set -o | grep -q 'pipefail'; then set -o pipefail; fi

# Python version to install, a prefix such as 3.12 picks the latest stable patch release
: "${PYTHON_VERSION:=3.12}"

# Tool cache root, as setup-python sees it
: "${PYTHON_TOOL_CACHE:="${RUNNER_TOOL_CACHE:-"${AGENT_TOOLSDIRECTORY:-"/opt/hostedtoolcache"}"}"}"

# Ubuntu version the build targets, empty to use the one of this system
: "${PYTHON_PLATFORM_VERSION=""}"

# Architecture of the build, as named in the manifest
: "${PYTHON_ARCH:=x64}"

# Directory of this script, where the jq filter lives
: "${PYTHON_ROOTDIR:="$( cd -P -- "$(dirname -- "$(command -v -- "$0")")" && pwd -P )"}"

# Manifest listing all the builds
: "${PYTHON_MANIFEST:="https://raw.githubusercontent.com/actions/python-versions/main/versions-manifest.json"}"

# Log level: 0=error, 1=warn, 2=info, 3=debug, 4=trace
: "${PYTHON_VERBOSE:=1}"


usage() {
  # Help is built from the comments after each getopts case.
  echo "$0 installs Python into the runner tool cache" && \
    grep "[[:space:]].)[[:space:]][[:space:]]*#" "$0" |
    sed 's/#//' |
    sed -E 's/([a-zA-Z-])\)/-\1/'
  printf \\nEnvironment:\\n
  set | grep '^PYTHON_' | sed 's/^PYTHON_/    PYTHON_/g'
  exit "${1:-0}"
}

while getopts ":p:t:vh-" opt; do
  case "$opt" in
    p) # Python version to install, a prefix picks the latest stable patch release
      PYTHON_VERSION=$OPTARG;;
    t) # Tool cache root
      PYTHON_TOOL_CACHE=$OPTARG;;
    v) # Increase verbosity each time repeated
      PYTHON_VERBOSE=$(( PYTHON_VERBOSE + 1 ));;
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
trace() { [ "$PYTHON_VERBOSE" -ge 4 ] && _log TRC "$@" || true; }
debug() { [ "$PYTHON_VERBOSE" -ge 3 ] && _log DBG "$@" || true; }
info()  { [ "$PYTHON_VERBOSE" -ge 2 ] && _log NFO "$@" || true; }
warn()  { [ "$PYTHON_VERBOSE" -ge 1 ] && _log WRN "$@" || true; }
error() { _log ERR "$@"; exit 1; }


silent() { "$@" >/dev/null 2>&1 </dev/null; }


cleanup() { rm -rf "${TMPDIR_PY:-}"; }


# Print the version and URL of the newest stable build matching the settings, from manifest $1.
pick_build() {
  jq -er \
    --arg version "$PYTHON_VERSION" \
    --arg platform "$PYTHON_PLATFORM_VERSION" \
    --arg arch "$PYTHON_ARCH" \
    -f "$PYTHON_ROOTDIR/python.jq" \
    "$1"
}


main() {
  silent command -v curl || error "curl command not found"
  silent command -v jq || error "jq command not found"
  silent command -v tar || error "tar command not found"
  silent command -v bash || error "bash command not found"
  [ -f "$PYTHON_ROOTDIR/python.jq" ] || error "No jq filter at %s" "$PYTHON_ROOTDIR/python.jq"

  if [ -z "$PYTHON_PLATFORM_VERSION" ]; then
    # shellcheck disable=SC1091 # os-release of the running system
    PYTHON_PLATFORM_VERSION=$(. /etc/os-release && printf %s "$VERSION_ID")
  fi

  TMPDIR_PY=$(mktemp -d)
  trap cleanup EXIT

  debug "Downloading manifest from %s" "$PYTHON_MANIFEST"
  curl -fsSL -o "$TMPDIR_PY/manifest.json" "$PYTHON_MANIFEST"
  jq -e . "$TMPDIR_PY/manifest.json" >/dev/null || error "Invalid manifest at %s" "$PYTHON_MANIFEST"
  _m_build=$(pick_build "$TMPDIR_PY/manifest.json") ||
    error "No stable Python %s for Ubuntu %s %s" "$PYTHON_VERSION" "$PYTHON_PLATFORM_VERSION" "$PYTHON_ARCH"
  _m_version=${_m_build%% *}
  _m_url=${_m_build#* }

  info "Installing Python %s from %s" "$_m_version" "$_m_url"
  mkdir -p "$TMPDIR_PY/python"
  curl -fsSL "$_m_url" | tar -xz -C "$TMPDIR_PY/python"
  # setup.sh copies the current directory into the tool cache and writes the .complete marker.
  (
    cd "$TMPDIR_PY/python"
    RUNNER_TOOL_CACHE=$PYTHON_TOOL_CACHE AGENT_TOOLSDIRECTORY=$PYTHON_TOOL_CACHE bash ./setup.sh >&2
  )

  _m_dir=$PYTHON_TOOL_CACHE/Python/$_m_version/$PYTHON_ARCH
  [ -f "$_m_dir.complete" ] || error "No completion marker at %s.complete" "$_m_dir"
  # Builds target one Ubuntu release: missing shared libraries show up as failed imports.
  "$_m_dir/bin/python" -c 'import ctypes, sqlite3, ssl, venv' ||
    error "Python %s cannot load its standard modules" "$_m_version"
  "$_m_dir/bin/python" -m pip cache purge >/dev/null 2>&1 || true
  info "Installed Python %s to %s" "$_m_version" "$_m_dir"
  unset _m_build _m_version _m_url _m_dir
}


main "$@"
