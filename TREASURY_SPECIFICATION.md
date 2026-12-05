# Treasury specification

## Custody model

The treasury is a separately configured Safe smart account. The Safe address itself holds native BNB and any approved ERC-20 assets; assets are not held in a dashboard, backend, operator EOA or custom withdrawal-controller contract. The Safe's own verified on-chain owners and threshold authorize execution. No Safe owner list or threshold is fabricated by this repository.

## Deposit and withdrawal

- **Receive:** native BNB can be sent to the Safe; ERC-20 deposits are ordinary token transfers to the Safe address. The token contract does not need a custody hook.
- **Observe:** the server reads token `balanceOf(Safe)` and native balance from the selected chain RPC. Explorer links are provided. These are point-in-time chain reads, not accounting or valuation.
- **Send:** Safe owners create, inspect, approve and execute a Safe transaction through the Safe interface. The token dashboard does not custody keys or execute a Safe withdrawal.
- **Audit:** underlying token/native transfers are on-chain. A complete treasury ledger needs an event indexer with reorg handling; the current dashboard only displays a bounded token `Transfer` window.
- **Policy:** an asset allowlist, signer threshold, proposal limits, approvals and withdrawal review policy require owner approval and must be configured in Safe/operations controls, not assumed here.

## Deployed Safe configuration

`script/DeployTreasury.s.sol` creates the treasury (and each role-holder Safe) as a **SafeL2 v1.4.1** proxy through the official canonical factory, so treasury executions also emit `SafeMultiSigTransaction` events that indexers and BscScan can trace.

| Contract | Canonical address (BSC 56 and 97) |
| --- | --- |
| SafeL2 singleton | `0x29fcB43b46531BcA003ddC8FCB67FFE91900C762` |
| SafeProxyFactory | `0x4e1DCf7AD4e460CfD30791CCC4F9c8a4f820ec67` |
| CompatibilityFallbackHandler | `0xfd0732Dc9E303f09fCEf3a7388Ad10A83459Ec99` |

Code hashes for these are pinned in `contracts/libraries/SafeV141.sol`, and the scripts refuse to run if the chain's code differs. Every privileged Safe must have a threshold of at least 2, only key-holder owners, the canonical fallback handler, no modules and no guard; `script/VerifyContracts.s.sol` re-checks all of this at any time. Modules and guards change who can move assets, so adding one is a governance change that needs its own review.

The token's roles are split across separate Safes: `admin` (role management), `minter`, `pauser`. The treasury Safe holds assets but no token role. Owner identities and the exact threshold remain open owner decisions.

## Safe validation gate

Before first deposit, independently confirm on the exact chain: Safe is officially supported; deployed singleton/proxy-factory version and bytecode; Safe address; owner set and threshold; signer recovery; Safe Transaction Service availability or fallback workflow; and explorer verification. A web UI accepting an address is not proof of a valid Safe. Safe network/version support can change; verify against current official Safe documentation at release time.

## Future extension

A self-hosted or official Safe Transaction Service may provide proposal/confirmation status if its endpoint, chain support, authentication, rate limits and freshness are verified. Until then, pending multisig transactions are explicitly unavailable in the dashboard and operators use Safe's own interface. No bespoke multisig algorithm is planned.
