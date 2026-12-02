# ADR-0027: c1_node_failed metric for nodes that fail after the stack reports success

- **Status:** Accepted by owner (2026-12-02; suggested by the reviewer on issue #2, approved by the Owner)
- **Requirements:** R10, R12
- **Related:** ADR-0023 (lag alarm), issue #2

## Context
The framework's `node-setup.sh` runs `cfn-signal` and starts `syncchecker.timer` **before** the blueprint's `node.sh`,
because setup can take hours. A failing `node.sh` therefore leaves the stack `CREATE_COMPLETE` with no working node.
In issue #2 sui-node aborted on a protocol-version mismatch and restarted every 30 s for days (7,383 restarts) unnoticed.
v2.1.0 capped restarts (start limit, `failed` unit) but nothing reported the failure. The lag alarm (ADR-0023) does not
cover it: a node that never executes a checkpoint publishes no stack-level `c1_seconds_behind`, and the alarm treats
missing data as not breaching.

## Decision
- `node.sh` clears `/var/lib/sui-blueprint/setup-failed` at start and writes it from an `EXIT` trap on a non-zero exit
  (root disk, so it survives a stop/start that wipes `/data`, until the next setup run).
- `syncchecker.sh` publishes `c1_node_failed` on every run, before its bootstrap early exit, with dimensions
  `InstanceId` and `StackName`: 1 when the marker exists, or when `/data/init-completed` exists and `node.service` is
  `failed`; otherwise 0. The decision is a pure helper (`sui_node_failed_value` in `user-data/common/node-status.sh`)
  with its own test.
- The README documents one alarm per stack (Maximum >= 1 over 5 minutes, missing data not breaching). The blueprint
  cannot create the alarm itself (ADR-0023). The instance role already allows `PutMetricData`
  (`CloudWatchAgentServerPolicy`).

## Alternatives considered
- **Count `inactive` as failed:** an operator stopping the service for maintenance would page.
- **Treat missing data as breaching:** the alarm would be in ALARM whenever no stack is deployed.
- **Fail the deploy instead:** the signal timing belongs to the framework, and waiting for hours of setup in
  CloudFormation is what the early signal avoids.

## Consequences
- Covers setup failures that leave the instance able to reach CloudWatch, and start-limit failures after setup. A node
  with no network access publishes nothing; that case fails `cdk deploy` instead, because the framework cannot
  download its assets or signal either (2026-12-02 attempt under VPC Block Public Access).
- One more metric per node and per stack ($0.30/month each) plus $0.10/month per alarm.
- Verified with unit tests, stubbed runs of `syncchecker.sh` (bash 3.2) and `node.sh` failure cases in Ubuntu 24.04
  (bash 5.2); not yet observed on a deployed node.
