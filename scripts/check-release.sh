#!/usr/bin/env bash
# SPDX-License-Identifier: Apache-2.0
#
# Compare each network's pinned sui-node release with the latest MystenLabs
# release for that network. When a network is behind, open one issue per new
# release in this repository (needs the GitHub CLI and GH_TOKEN with
# issues:write; the release-watch workflow provides both).
#
# It also compares the protocol version the network runs now with the highest
# one the pinned release supports. When the network is past it, a fresh deploy
# of the pinned release aborts at start (issue #2), so it opens a separate
# "protocol" issue and exits 1, which fails the workflow run.
#
# Usage: scripts/check-release.sh            # open issues when behind
#        DRY_RUN=1 scripts/check-release.sh  # only print what it finds
set -euo pipefail
cd "$(dirname "${BASH_SOURCE[0]}")/.."
# shellcheck source=scripts/release-lib.sh
. scripts/release-lib.sh

# Open an issue titled $1 with body $2 unless one with that title exists (any state).
open_issue() {
    local title="$1" body="$2" existing
    if [ -n "${DRY_RUN:-}" ]; then
        echo "  (dry run) would open issue: $title"
        return
    fi
    existing="$(gh issue list --state all --search "\"$title\" in:title" --json title \
        --jq ".[] | select(.title == \"$title\") | .title")"
    if [ -n "$existing" ]; then
        echo "  issue already exists: $title"
        return
    fi
    gh issue create --title "$title" --body "$body"
}

broken=""
for net in $(networks); do
    pinned_cfg="$(pinned_config "$net")"
    pinned="$(version_of_config "$pinned_cfg")"
    [ -n "$pinned" ] || die "cannot parse a version from $pinned_cfg"

    latest_full="$(latest_tag "$net")"
    [ -n "$latest_full" ] || die "no published $net-v* release found in $SUI_REPO"
    latest="${latest_full#"$net"-}"

    pinned_max="$(max_protocol_of_tag "$net-$pinned")"
    latest_max="$(max_protocol_of_tag "$latest_full")"
    live="$(live_protocol "$net")"
    echo "protocol: $net runs ${live:-unknown}; $net-$pinned supports up to ${pinned_max:-unknown}; $latest_full up to ${latest_max:-unknown}"

    read -r -d '' bump_steps <<EOF || true
To bump, from a clone of this repository:

\`\`\`bash
scripts/bump.sh --show             # pinned versions and latest releases
scripts/bump.sh $net $latest
scripts/validate.sh                # tests + cdk synth
\`\`\`
EOF

    net_broken=false
    if [ -n "$live" ] && [ -n "$pinned_max" ] && [ "$live" -gt "$pinned_max" ]; then
        echo "BROKEN: $net runs protocol $live, but $net-$pinned supports up to $pinned_max"
        broken="$broken $net"
        net_broken=true
        read -r -d '' body <<EOF || true
**A fresh deploy of this blueprint on $net fails.** $net runs protocol version $live, and the pinned \`$net-$pinned\` (\`$pinned_cfg\`) supports up to $pinned_max, so sui-node aborts at start with "Please upgrade the binary" (see #2). Running nodes on the pinned release have stopped following the chain.

[$latest_full](https://github.com/$SUI_REPO/releases/tag/$latest_full) supports up to ${latest_max:-unknown}. Bump and tag a new blueprint release as soon as possible; running single nodes can move first with \`scripts/upgrade-in-place.sh\`.

$bump_steps
EOF
        open_issue "Release watch: Sui $net protocol $live is past the pinned $pinned" "$body"
    fi

    if [ "$(newer_version "$pinned" "$latest")" = "$pinned" ]; then
        echo "up to date: $net pins $pinned (latest release: $latest_full)"
        continue
    fi
    echo "behind: $net pins $pinned, latest release is $latest_full"

    protocol_note=""
    if [ "$net_broken" = "true" ]; then
        protocol_note="**Protocol:** $net already runs protocol $live, past the pinned release's $pinned_max; see the \"protocol $live is past the pinned $pinned\" issue."
    elif [ -n "$pinned_max" ] && [ -n "$latest_max" ] && [ "$latest_max" -gt "$pinned_max" ]; then
        protocol_note="**Protocol upgrade:** $latest_full supports protocol version $latest_max; the pinned release stops at $pinned_max ($net runs ${live:-unknown} now). Once $net activates a version above $pinned_max, the pinned release can no longer start, so bump before then."
    fi
    read -r -d '' body <<EOF || true
This blueprint pins \`$net-$pinned\` (\`$pinned_cfg\`). [$latest_full](https://github.com/$SUI_REPO/releases/tag/$latest_full) is now the latest $net release.

$protocol_note

Before bumping, read the release notes for \`fullnode.yaml\`, \`sui-tool\` or protocol-version changes. A node that falls too far behind can stop following the chain when the protocol version moves.

$bump_steps

Close this issue if you decide to skip the release; it will not be reopened.
EOF
    open_issue "Release watch: Sui $latest_full is available" "$body"
done

if [ -n "$broken" ]; then
    die "pinned release is behind the live protocol version on:$broken"
fi
