#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Justin F
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Drive the dev container (.devcontainer/) from a terminal, without VS Code.
# Needs the devcontainer CLI (@devcontainers/cli) and a Podman client that
# reaches the host's Podman: run it from a toolbox that has both, so nothing
# extra goes on the host. docs/dev-environment.md, "From the command line",
# has the one-time setup.
#
# Usage: scripts/devcontainer.sh COMMAND [ARGS...]
#   up            build the image if needed and start the container
#   rebuild       rebuild the image without the layer cache (picks up a new
#                 Fedora, Rust or Claude Code), then recreate the container
#   shell         interactive shell in the container
#   claude [...]  Claude Code in the container, in the workspace
#   exec CMD...   run CMD in the workspace, e.g. `exec make native-build`
#   stop          stop the container (`up` starts it again)
#
# DEVCONTAINER_DOCKER_PATH picks the container CLI (default: podman).
set -euo pipefail

workspace="$(cd "$(dirname "$0")/.." && pwd)"
docker_path="${DEVCONTAINER_DOCKER_PATH:-podman}"

usage() {
    sed -n '/^# Usage:/,/^# DEVCONTAINER_DOCKER_PATH/s/^# \{0,1\}//p' "$0" >&2
    exit 2
}

if ! command -v devcontainer >/dev/null; then
    echo "devcontainer CLI not found: run this from the toolbox that has it" \
        "(docs/dev-environment.md, \"From the command line\")." >&2
    exit 1
fi

dc() {
    local cmd="$1"
    shift
    devcontainer "$cmd" --workspace-folder "$workspace" --docker-path "$docker_path" "$@"
}

# Starts the container first if it isn't running, so every command works
# from cold. Quiet: `up` prints a JSON result on success.
ensure_up() {
    dc up >/dev/null
}

[ $# -ge 1 ] || usage
command="$1"
shift

case "$command" in
    up)
        dc up "$@"
        ;;
    rebuild)
        dc up --build-no-cache --remove-existing-container "$@"
        ;;
    shell)
        ensure_up
        dc exec bash -l
        ;;
    claude)
        ensure_up
        dc exec claude "$@"
        ;;
    exec)
        [ $# -ge 1 ] || usage
        ensure_up
        dc exec "$@"
        ;;
    stop)
        ids="$("$docker_path" ps -q --filter "label=devcontainer.local_folder=$workspace")"
        if [ -n "$ids" ]; then
            # shellcheck disable=SC2086 # one ID per word
            "$docker_path" stop $ids
        fi
        ;;
    *)
        usage
        ;;
esac
