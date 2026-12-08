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
# Git identity and signing work as they do in VS Code: the host's SSH agent
# ($SSH_AUTH_SOCK, the 1Password agent) is mounted into the container, and the
# host's ~/.gitconfig and ~/.config/git/allowed_signers are copied in, so the
# host's copies stay the source of truth. The copy happens when the container
# is new or those files have changed on the host, and then replaces the
# container's copies: make lasting git config changes on the host, since one
# made with `git config --global` in the container is lost at the next copy.
# The agent mount is set when the container is created: after changing agents,
# run `rebuild`.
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

# The host's SSH agent, at a fixed path inside the container. Without one on
# the host, git still works but can't sign or push over SSH.
agent_target=/tmp/ssh-agent.sock
up_args=()
exec_args=()
if [ -S "${SSH_AUTH_SOCK:-}" ]; then
    up_args+=(--mount "type=bind,source=$SSH_AUTH_SOCK,target=$agent_target")
    exec_args+=(--remote-env "SSH_AUTH_SOCK=$agent_target")
fi

# Copies the host's git config in, as VS Code does when it attaches: both
# files in one tar stream, so one `devcontainer exec`. A stamp file per
# container (under $XDG_RUNTIME_DIR, so it's cleared at logout) holds a hash of
# what was last copied, and the copy is skipped while the host's files match
# it, which saves the exec on most commands. A failed copy warns rather than
# stopping the command: git still runs, just without the host's identity.
#
# Usage: copy_git_config CONTAINER_ID
copy_git_config() {
    local id="$1" files=() hash stamp
    [ -f ~/.gitconfig ] && files+=(.gitconfig)
    [ -f ~/.config/git/allowed_signers ] && files+=(.config/git/allowed_signers)
    [ ${#files[@]} -gt 0 ] || return 0

    if ! hash="$(cd ~ && sha256sum "${files[@]}" | sha256sum)"; then
        echo "warning: couldn't read ~/.gitconfig to copy it into the container" >&2
        return 0
    fi
    stamp="${XDG_RUNTIME_DIR:-/tmp}/devcontainer-git-config/$id"
    if [ -n "$id" ] && [ "$(cat "$stamp" 2>/dev/null)" = "$hash" ]; then
        return 0
    fi

    # -h follows symlinks (dotfile managers make these), as sha256sum does.
    if tar -C ~ -chf - "${files[@]}" \
        | dc exec sh -c 'tar -C ~ --no-same-owner -xf -' >/dev/null; then
        if [ -n "$id" ]; then
            mkdir -p "$(dirname "$stamp")"
            printf '%s\n' "$hash" > "$stamp"
        fi
    else
        echo "warning: couldn't copy ~/.gitconfig into the container" >&2
    fi
}

# Runs `devcontainer up` with ARGS, then copies the git config in. Quiet on
# success; on failure it prints up's JSON result, which carries the error.
#
# Usage: up_and_copy [ARGS...]
up_and_copy() {
    local out id
    if ! out="$(dc up "${up_args[@]}" "$@")"; then
        printf '%s\n' "$out" >&2
        return 1
    fi
    # If the JSON format changes and this finds nothing, copy_git_config just
    # copies every time and writes no stamp.
    id="$(printf '%s\n' "$out" | sed -n 's/.*"containerId":"\([^"]*\)".*/\1/p')"
    copy_git_config "$id"
}

# Starts the container first if it isn't running, so every command works
# from cold.
ensure_up() {
    up_and_copy
}

[ $# -ge 1 ] || usage
command="$1"
shift

case "$command" in
    up)
        up_and_copy "$@"
        echo "Container is up."
        ;;
    rebuild)
        up_and_copy --build-no-cache --remove-existing-container "$@"
        echo "Container rebuilt and up."
        ;;
    shell)
        ensure_up
        dc exec "${exec_args[@]}" bash -l
        ;;
    claude)
        ensure_up
        dc exec "${exec_args[@]}" claude "$@"
        ;;
    exec)
        [ $# -ge 1 ] || usage
        ensure_up
        dc exec "${exec_args[@]}" "$@"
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
