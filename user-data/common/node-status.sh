#!/bin/bash
# Copyright Amazon.com, Inc. or its affiliates. All Rights Reserved.
# SPDX-License-Identifier: Apache-2.0

# Node failure status for node.sh and syncchecker.sh (sourced, not run). Kept
# free of side effects so it can be tested on its own. See ADR-0027.
#
# The framework signals CloudFormation before node.sh runs, so a failed setup
# leaves the stack CREATE_COMPLETE with no working node (issue #2). node.sh
# records the failure in SUI_SETUP_FAILED_MARKER (root disk, so it survives a
# stop/start that wipes /data), and syncchecker.sh publishes c1_node_failed.

# shellcheck disable=SC2034  # used by the scripts that source this file
SUI_SETUP_FAILED_MARKER="/var/lib/sui-blueprint/setup-failed"

# c1_node_failed value: 1 when the node needs an operator, 0 otherwise.
#   $1 "true" when the setup-failed marker exists
#   $2 "true" when /data/init-completed exists
#   $3 output of `systemctl is-failed node.service` (failed, active, inactive, ...)
# The unit only counts once setup has completed: during setup node.sh owns it.
# "failed" is what systemd leaves after the start limit (5 starts in 15 min).
# A unit an operator stopped is "inactive" and does not count.
sui_node_failed_value() {
    local marker="$1" init_completed="$2" unit_state="$3"
    if [ "$marker" = "true" ]; then
        echo 1
    elif [ "$init_completed" = "true" ] && [ "$unit_state" = "failed" ]; then
        echo 1
    else
        echo 0
    fi
}
