# Token specification — `FixedSupplyToken`

| Property | Value |
| --- | --- |
| Standard | BEP-20 (ERC-20 on BNB Smart Chain), OpenZeppelin Contracts 5.6.1 `ERC20` |
| Decimals | 18 |
| Supply | Created once in the constructor; `totalSupply()` can never change afterwards |
| Hard limit | `MAX_SUPPLY = 10,000,000,000 × 10^18`; the constructor reverts with `SupplyAboveMaximum` above it |
| Mint | None. There is no function that creates tokens after deployment |
| Burn | None. Supply cannot shrink either |
| Transfer fee | 0%. No fee, tax, reflection or max-wallet logic; recipients get exactly the amount sent |
| Pause / blacklist | None |
| Owner / admin | None. The contract has no privileged account |
| Upgradeability | None. No proxy |
| Functions | `name`, `symbol`, `decimals`, `totalSupply`, `balanceOf`, `transfer`, `transferFrom`, `approve`, `allowance`, `MAX_SUPPLY` |
| Events | Standard `Transfer` and `Approval`; the initial issuance appears as `Transfer` from the zero address |

## Constructor

`constructor(string name, string symbol, address[] recipients, uint256[] amounts)`

The sum of `amounts` is the fixed total supply. Rejected: empty name or symbol, no recipients, mismatched array lengths, zero recipient, zero amount, sum above `MAX_SUPPLY`.

`DeploySystem` issues to two recipients: the pool allocation to the deployer, who immediately places all of it in the PancakeSwap pool, and the rest to the treasury Safe. The deployer ends with zero tokens; the script checks this.

## Verifiability

- Source verified on BscScan shows every function listed above and nothing else.
- Because the contract has no immutables, every deployment has identical runtime code. `VerifyContracts` compares the on-chain code hash to the compiled code; a match proves no extra function exists.

## Defaults (placeholders until the client decides)

From `config/bsc-testnet.json` / `config/bsc-mainnet.json`: name `DOLR`, symbol `DOLR`, total supply 10,000,000,000, of which 2,000,000,000 go to the pool and 8,000,000,000 to the treasury Safe. Name, symbol and supply are fixed inside a deployed token; changing them means deploying a new one.

## What the token does not promise

No redemption for USDT, no price, no yield. The reserve and what it covers per token are described in [`TREASURY_SPECIFICATION.md`](./TREASURY_SPECIFICATION.md).
