# Token specification — DigitalAssetToken

## Design status

Candidate ERC-20 implementation for BNB Smart Chain. It is non-upgradeable and has not been deployed or audited. Token economics and production constructor arguments remain owner decisions.

## Interface and parameters

| Property | Definition |
|---|---|
| Standard | ERC-20 (BEP-20-compatible interface on BSC) via OpenZeppelin `ERC20` |
| Name / symbol | Constructor parameters; must be finalized before deployment |
| Decimals | OpenZeppelin default, 18; display metadata only, arithmetic remains integer base units |
| Initial supply | Constructor amount in base units; minted once to a nonzero recipient; may be zero |
| Maximum supply | Constructor-fixed, nonzero cap; initial supply cannot exceed it; cannot be changed post-deployment |

Testnet placeholder defaults live in `config/bsc-testnet.json`: name `Digital Asset Token`, symbol `DAT`, initial supply 100,000,000 (to the treasury Safe), maximum supply 1,000,000,000. They exist only so the deployment flow can run; they are **not** owner-approved economics and must be replaced before any mainnet decision.
| Total supply | ERC-20 `totalSupply()`; falls when tokens are burned |
| Lifetime minted | `totalMinted()`; counts constructor and subsequent successful issuance, including tokens later burned |
| Cumulative burned | `totalBurned()`; counts all successful burns; can exceed the cap if supply is later re-issued |
| Circulating supply | Intentionally undefined until treasury/vesting/restricted-address policy is approved |

## Operations

- ERC-20 `transfer`, `transferFrom`, `approve`, `allowance`, `balanceOf`, `totalSupply` are provided by OpenZeppelin.
- `mint(address,uint256)` requires `MINTER_ROLE`, rejects a zero recipient through ERC-20 validation and reverts if the cap would be exceeded.
- `burn(uint256)` burns caller-owned balance. `burnFrom(address,uint256)` requires sufficient ERC-20 allowance; this is not a privileged seizure mechanism.
- `pause()` and `unpause()` require `PAUSER_ROLE`; OpenZeppelin's pause hook blocks transfers, mint and burn while paused.
- `maxSupply()` is immutable; there is no cap adjustment, upgrade, permit, tax, blacklist, recovery or bridge function.

## Events and errors

- Standard `Transfer`/`Approval` and OpenZeppelin role/pause events are emitted.
- `TokensMinted(address indexed to,uint256 amount)` and `TokensBurned(address indexed from,uint256 amount)` make issuance/burn monitoring explicit.
- OpenZeppelin custom errors cover access control, cap overflow, invalid addresses/balances/allowances and paused operations.
- Constructor validates nonzero administrator/minter/pauser/recipient, distinct privileged addresses, nonzero cap and `initialSupply <= maxSupply`.

## Invariants

1. `totalSupply() <= maxSupply()` always.
2. `totalBurned()` is monotonic and no greater than cumulative successful minted amount; it does not affect `maxSupply`.
3. Unauthorized accounts cannot mint, pause or unpause.
4. Burning never spends another holder's tokens without allowance.
5. All balances and supply use base units; UI must use the on-chain decimals value.

## Compatibility note

No TRC-20 support is implied. A TRON version needs a separate compiler/toolchain compatibility review, chain adapter, wallet, network/explorer settings, tests and testnet deployment. Permit/EIP-2612 is omitted because it is not required for the baseline and adds signature/domain-separation complexity.
