# Deployment manifests

This folder records real deployments. It is empty until one happens: **nothing from this repository has been deployed to a public network yet.**

`script/DeployTreasury.s.sol` and `script/DeploySystem.s.sol` write here only with `--broadcast` or `--resume`; simulations write nothing. Each chain has its own folder named by chain ID:

```
deployments/
  97/
    safe-treasury.json   # Safe address, owners, threshold, salt nonce, Safe version and contracts
    system.json          # token, reserve asset, router, factory, pair, liquidity lock and release
                         # time, LP locked, reserve vault, minimum, deposit and release time
```

`VerifyContracts`, the dashboard and the monitoring bot read their addresses from these files. Transaction hashes are in `broadcast/<Script>/<chainId>/run-latest.json`; commit both together with the commit hash that produced them.

Do not edit a manifest by hand and never copy a testnet manifest to mainnet. A manifest only shows the script ran; release evidence also needs BscScan source verification and a passing `VerifyContracts` run. Local rehearsals write to the git-ignored `deployments/.rehearsal/`.
