#!/bin/sh
set -eu
repo_dir=$(CDPATH= cd -- "$(dirname -- "$0")/.." && pwd)
check_dir=$(mktemp -d "${TMPDIR:-/tmp}/agent-intent.XXXXXX")
trap 'rm -rf "$check_dir"' EXIT HUP INT TERM
swiftc -swift-version 5 -parse-as-library -module-cache-path "$check_dir/module-cache" \
    "$repo_dir/PlusProtoApp/AgentSearch/ChatPresets.swift" \
    "$repo_dir/PlusProtoApp/AgentSearch/AgentStatus.swift" \
    "$repo_dir/Tests/AgentIntentChecks.swift" -o "$check_dir/checks"
"$check_dir/checks"
