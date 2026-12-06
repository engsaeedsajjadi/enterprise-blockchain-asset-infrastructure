# Access control

The system is built so that, after deployment, almost nothing has privileged access.

| Contract | Privileged functions | Who |
| --- | --- | --- |
| `FixedSupplyToken` | None | — |
| `ReserveVault` | None. `release()` works for anyone after the release time and pays only the treasury Safe; `sweep()` sends stray tokens (never the reserve) to the treasury Safe | — |
| `LiquidityLock` | Same as `ReserveVault` | — |
| Treasury Safe | Every transfer of treasury assets, owner and threshold changes | 3 of 5 owners (default) |
| Deployer key | Nothing after deployment. It ends with no tokens, no LP and no role; `DeploySystem` checks this | — |

There are deliberately no `MINTER`, `PAUSER`, `BURNER`, `OPERATOR` or `AUDITOR` roles: the client's requirements (fixed supply, no fees) leave nothing for them to do, and every role is a key that could be stolen. Auditors need no role; everything is readable on-chain.

## Treasury Safe policy

Enforced by `DeployTreasury` before creation and by `VerifyContracts` and the bot afterwards:

- threshold at least the configured value (3), never below 2;
- owners are key holders (externally owned accounts, optionally EIP-7702 delegated), not contracts;
- canonical Safe v1.4.1 code, canonical fallback handler, no modules, no guard.

Changing owners or the threshold is done in the Safe interface and itself needs the current threshold of signatures. The bot sends a critical alert for any owner, threshold, module, guard or fallback-handler change.

## Keys

No private key or secret is in the repository. Deployment signers come from the command line (`--ledger`, `--trezor`, or an encrypted Foundry keystore with `--account`/`--keystore`). Mainnet Safe owners must be different people, each with a hardware wallet.
