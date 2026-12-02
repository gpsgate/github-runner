# syntax=docker/dockerfile:1
# Runner image with the tools of gpsgate's CI baked in, so jobs skip their downloads.
ARG IMAGE=ghcr.io/efrecon/runner-krunvm-ubuntu
ARG TAG=latest

# Pre-commit configuration to install hooks for. Override with the live file through:
#   --build-context precommit=/path/to/gpsgate-master
FROM scratch AS precommit
COPY precommit/.pre-commit-config.yaml /

FROM ${IMAGE}:${TAG}

# Versions default to the pins of gpsgate's workflows.
ARG PYTHON_VERSION=3.12
ARG DOTNET_CHANNEL=10.0
ARG PRE_COMMIT_VERSION=4.6.0
ARG CSHARPIER_VERSION=1.2.5
ARG SEMGREP_VERSION=1.172.0
ARG SARIF_TOOLS_VERSION=3.0.5

LABEL org.opencontainers.image.description="GitHub runner for krunvm, with Python ${PYTHON_VERSION}, .NET ${DOTNET_CHANNEL}, pre-commit ${PRE_COMMIT_VERSION}, csharpier ${CSHARPIER_VERSION}, semgrep ${SEMGREP_VERSION} and sarif-tools ${SARIF_TOOLS_VERSION}"

ENV RUNNER_TOOL_CACHE=/opt/hostedtoolcache \
    AGENT_TOOLSDIRECTORY=/opt/hostedtoolcache \
    DOTNET_CLI_TELEMETRY_OPTOUT=1 \
    DOTNET_NOLOGO=1

SHELL ["/bin/sh", "-eu", "-c"]

COPY bin/*.sh /opt/github-runner/bin/

USER root
RUN /opt/github-runner/bin/dotnet.sh -v -c "$DOTNET_CHANNEL"

# Read-only store for images pre-pulled on the host, e.g. MegaLinter, mounted with msb -M.
RUN sed -i '/^#additionalimagestores/,/^#\]/ s/^#//' /etc/containers/storage.conf \
    && grep -q '^"/usr/lib/containers/storage",' /etc/containers/storage.conf \
    && mkdir -p /usr/lib/containers/storage

# The tool cache and the caches of the CI workflows belong to the runner user.
USER runner
WORKDIR /home/runner

RUN /opt/github-runner/bin/python.sh -v -p "$PYTHON_VERSION"

COPY --from=precommit --chown=runner:runner /.pre-commit-config.yaml /tmp/precommit/
RUN PRE_COMMIT_VERSION="$PRE_COMMIT_VERSION" \
      /opt/github-runner/bin/pre-commit.sh -v \
        -p "$PYTHON_VERSION" \
        -c "$CSHARPIER_VERSION" \
        -- /tmp/precommit/.pre-commit-config.yaml \
    && rm -rf /tmp/precommit "$HOME/.cache/pip" "$HOME/.nuget/packages"

# Same venv as the semgrep job of CI.yml, which only creates it on a cache miss.
RUN py=$(find "$RUNNER_TOOL_CACHE/Python" -mindepth 1 -maxdepth 1 \
             \( -name "$PYTHON_VERSION" -o -name "$PYTHON_VERSION.*" \) | sort -V | tail -n 1) \
    && [ -x "$py/x64/bin/python" ] \
    && "$py/x64/bin/python" -m venv "$HOME/.venvs/semgrep" \
    && "$HOME/.venvs/semgrep/bin/pip" install --no-cache-dir --disable-pip-version-check \
         "semgrep==$SEMGREP_VERSION" \
         "sarif-tools==$SARIF_TOOLS_VERSION"

# The base entrypoint starts as root and drops to the runner user.
USER root
WORKDIR /
