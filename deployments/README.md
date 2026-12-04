# Deployment manifests

This folder records real deployments. It is empty until one happens: **no contract from this repository has been deployed yet.**

`script/DeployTreasury.s.sol` and `script/DeployToken.s.sol` write here only when run with `--broadcast` or `--resume`; simulations write nothing. Each chain gets its own folder named by chain ID:

```
deployments/
  97/
    safe-treasury.json   # Safe address, owners, threshold, salt nonce, Safe version and contracts
    safe-admin.json
    safe-minter.json
    safe-pauser.json
    token.json           # token address, constructor arguments, role-holder Safes
```

Transaction hashes and blocks are not in these files; Foundry writes them to `broadcast/<Script>/<chainId>/run-latest.json`. Commit both together with the commit hash that produced them.

Do not edit a manifest by hand, and never copy a testnet manifest to mainnet. A manifest proves only that the script ran; release evidence also needs BscScan source verification and a passing `script/VerifyContracts.s.sol` run (see `DEPLOYMENT.md`).
