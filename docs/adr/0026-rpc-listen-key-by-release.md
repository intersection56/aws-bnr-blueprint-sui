# ADR-0026: RPC listen key follows the installed sui-node release

- **Status:** Accepted by owner (2026-12-02; proposed by the agent, approved with the v2.2.0 updates)
- **Requirements:** R3 (private RPC), R2 (2.8)

## Context
Since v1.85.0 (sui PR #28724) a full node reads its plaintext RPC listen address from `rpc.http-address`. The
top-level `json-rpc-address` this blueprint used still works when `rpc.http-address` is unset, but it is deprecated,
logs a warning at startup and "will be removed" (`sui-node/src/lib.rs`, mainnet-v1.85.2). Releases before v1.85.0
do not know `rpc.http-address`; `fullnode.yaml` is not parsed with `deny_unknown_fields`, so they ignore it and listen
on the default `0.0.0.0:9000`, all interfaces instead of the internal IP (ADR-0009).

## Decision
- `write-fullnode-config.sh` reads the installed release marker (written by `install-sui-binaries.sh`, which runs
  first) and writes `rpc.http-address` for v1.85.0 and later, otherwise `json-rpc-address`. A missing or unknown
  marker gets `json-rpc-address`, which every release honours.
- `upgrade-in-place.sh` rewrites `fullnode.yaml` after installing the new binary and before the restart, so the key
  matches the binary in both directions (including `--allow-downgrade`).
- The helper (`sui_rpc_listen_key` in `sui-version.sh`) is tested on its own.

## Alternatives considered
- **Keep `json-rpc-address`:** works today, but warns on every start and breaks when upstream removes it.
- **Write both keys:** new releases use `rpc.http-address` but still warn because `json-rpc-address` is set.
- **Only `rpc.http-address`:** an older binary (downgrade, or an old marker) would listen on all interfaces.

## Consequences
- Nodes deployed with v2.1.0 or earlier keep `json-rpc-address` until redeployed or upgraded in place with this
  blueprint's scripts on the host; both keys bind the internal IP.
- The security group still limits 9000/tcp to the VPC CIDR whichever key is used.
