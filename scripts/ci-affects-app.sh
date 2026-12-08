#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Justin F
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Prints `true` when the changes between two commits can affect the app (its
# build, tests or bundle), `false` when they only touch files the Flatpak
# build never reads: docs, top-level Markdown, the dev container, the test
# Immich stack and GitHub's issue and Dependabot settings. CI uses it to skip
# the Flatpak build and tests, the nightly to skip a bundle with nothing new
# in it.
#
# Usage: ci-affects-app.sh BASE HEAD
#
# Anything that can't be compared (a missing or all-zero BASE, a shallow
# clone without it) counts as affecting the app, so the check fails safe.
set -euo pipefail

base="${1:-}"
head="${2:-HEAD}"

if [[ -z "$base" || "$base" =~ ^0+$ ]] || ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    echo true
    exit 0
fi

# Keep this list in step with the paths-ignore lists in
# .github/workflows/codeql.yml, which can't call this script.
#
# Markdown only at the top level: a .md file deeper in the tree might one
# day be embedded in the build.
ignored() {
    case "$1" in
        docs/* | .devcontainer/* | dev/* | scripts/devcontainer.sh | \
            .github/ISSUE_TEMPLATE/* | .github/pull_request_template.md | .github/dependabot.yml)
            return 0
            ;;
    esac
    [[ "$1" == *.md && "$1" != */* ]]
}

# Three dots: what HEAD changed since it left BASE, not what BASE gained since.
# No renames, so a move lists both paths: src/x.rs to docs/x.rs still counts.
# Captured first because a failing command in a process substitution escapes
# set -e; if the diff fails (BASE no longer shares history with HEAD, say),
# fail safe.
if ! files="$(git diff --name-only --no-renames "$base...$head")"; then
    echo true
    exit 0
fi

while IFS= read -r path; do
    if [[ -n "$path" ]] && ! ignored "$path"; then
        echo true
        exit 0
    fi
done <<<"$files"

echo false
