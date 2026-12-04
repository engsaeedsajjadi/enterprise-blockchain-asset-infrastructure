# Operations guide

## Day-one setup

1. Review `REQUIREMENTS.md` and resolve owner decisions before choosing production constructor arguments.
2. Add a provider RPC URL and verified testnet token/Safe addresses to server-only environment variables. Leave mainnet write gate false.
3. Visit the dashboard and confirm it reports the expected chain ID and latest block. Compare the contract address, metadata and balances in BscScan Testnet and an independent RPC.
4. Connect a test wallet only after checking its account and network. Wallet connection does not grant a contract role.
5. For treasury activity, use Safe's own interface, verify calldata/recipient/asset and obtain the Safe threshold. The dashboard cannot bypass or replace this step.

## Routine monitoring

- Monitor provider reachability, observed chain ID, block freshness, API errors and log-range failures.
- Alert on `TokensMinted`, `TokensBurned`, `Paused`, `Unpaused`, role grants/revocations and all treasury transfers.
- Compare current supply with the immutable cap; independently reconcile Transfer logs and Safe balances.
- Keep role membership, Safe owner/threshold changes and service configuration under two-person change control.
- Distinguish “no events in sample” from a full historical absence; use explorer/indexer for complete history.

## Incident response

1. Stop operator-initiated writes; disconnect suspicious interfaces and preserve transaction hashes/logs.
2. Independently verify chain, token address, Safe bytecode, roles and current block through a second trusted source.
3. If authorized and appropriate, Safe signers may pause the token. Confirm business impact and coordinate; do not promise recovery or reversibility.
4. Revoke compromised roles/change Safe owners through the relevant Safe governance procedure. Never share seed phrases with support staff.
5. Preserve evidence, notify stakeholders under the approved communications plan, remediate, review and publish a post-incident report.

## Mainnet controls

`ALLOW_MAINNET_WRITES` defaults to false. Only a named, authorized release operator may change it after written owner approval and independent release review. The application setting cannot deploy a contract or approve a Safe transaction. Keep mainnet RPC credentials outside the repository and do not log them.
