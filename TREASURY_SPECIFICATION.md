# Treasury, reserve and liquidity specification

Three separate on-chain holders, each with one job:

| Holder | Holds | Who can move it |
| --- | --- | --- |
| Treasury Safe (Safe v1.4.1, SafeL2) | Tokens not placed in the pool; any unlocked assets | 3 of 5 owners (default), via Safe transactions |
| `ReserveVault` | The USDT reserve | Nobody before `releaseTime`; afterwards anyone may trigger `release()`, which pays only the treasury Safe |
| `LiquidityLock` | All PancakeSwap LP tokens except the pool's permanent 1,000-unit minimum | Same rule as the reserve |

## Treasury Safe

Created by `script/DeployTreasury.s.sol` through the official canonical Safe factory. Canonical addresses on BSC (56 and 97):

| Contract | Address |
| --- | --- |
| SafeL2 singleton | `0x29fcB43b46531BcA003ddC8FCB67FFE91900C762` |
| SafeProxyFactory | `0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67` |
| CompatibilityFallbackHandler | `0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99` |

Their code hashes are pinned in `contracts/libraries/SafeV141.sol`; the scripts refuse to run if the chain's code differs. Enforced policy: threshold at least 2 (configured 3), not above the owner count, key-holder owners only, no duplicates, canonical fallback handler, no modules, no guard. Modules and guards change who can move assets, so adding one is a governance change needing its own review; the monitoring bot alerts on both.

## Reserve (`ReserveVault`)

- Asset: USDT (`0x55d398326f99059fF775485246999027B3197955`, 18 decimals) on mainnet. On testnet a configured test token, or a labelled "Test USD (testnet only)" token deployed by the script.
- `minimumReserve`: declared at deployment (default 500 USDT). `meetsMinimumReserve()` is true when the locked balance is at least this.
- Deposits are plain transfers; anyone can add. Nothing can be withdrawn before `releaseTime` (default 365 days), so the reserve can only grow until then.
- `backingPerToken()` = reserve × 10^18 ÷ token total supply, in USDT base units. With 500 USDT and 10,000,000,000 tokens this is 0.00000005 USDT per token. This is what the reserve covers, not a market price.
- `report()` returns reserve, minimum, whether it is met, token supply, backing per token and unlock time in one call. The dashboard and the bot use it.
- The supply is independent of the reserve; there is no redemption.

## Liquidity (`LiquidityLock`)

- `DeploySystem` creates the DOLR/USDT pair on PancakeSwap V2 (factory and router addresses in `contracts/libraries/BscAddresses.sol`, from PancakeSwap's documentation) and calls `addLiquidity` with `to` set to the lock, so LP tokens are minted straight into it and no person ever holds them.
- Without LP tokens nobody can remove liquidity. The lock releases after `releaseTime` (default 365 days), and only to the treasury Safe.
- The script refuses to use a pair that already has liquidity, so nobody can set the starting price before the deployment.
- The starting price is the ratio of the two amounts in the config (default 2,000,000,000 DOLR : 100 USDT, which equals the backing per token above). The client decides these amounts.

## Release and after

When a lock reaches its release time, the funds can be moved to the treasury Safe. From there, every movement needs 3 of 5 signatures. The bot warns 30 days before each release and alerts on the release itself.
