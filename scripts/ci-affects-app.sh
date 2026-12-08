#!/usr/bin/env bash
# SPDX-FileCopyrightText: 2026 Justin F
# SPDX-License-Identifier: GPL-3.0-or-later
#
# Prints `true` when the changes between two commits can affect the app (its
# build, tests or bundle), `false` when they only touch files the Flatpak build
# never reads: docs, Markdown, the dev container, the test Immich stack and
# GitHub's issue and Dependabot settings. CI uses it to skip the Flatpak build
# and tests, the nightly to skip a bundle with nothing new in it.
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

# Three dots: what HEAD changed since it left BASE, not what BASE gained since.
while IFS= read -r path; do
    case "$path" in
        docs/* | *.md | .devcontainer/* | dev/* | scripts/devcontainer.sh | \
            .github/ISSUE_TEMPLATE/* | .github/dependabot.yml) ;;
        *)
            echo true
            exit 0
            ;;
    esac
done < <(git diff --name-only "$base...$head")

echo false
