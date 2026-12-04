# Treasury specification

## Custody model

The treasury is a separately configured Safe smart account. The Safe address itself holds native BNB and any approved ERC-20 assets; assets are not held in a dashboard, backend, operator EOA or custom withdrawal-controller contract. The Safe's own verified on-chain owners and threshold authorize execution. No Safe owner list or threshold is fabricated by this repository.

## Deposit and withdrawal

- **Receive:** native BNB can be sent to the Safe; ERC-20 deposits are ordinary token transfers to the Safe address. The token contract does not need a custody hook.
- **Observe:** the server reads token `balanceOf(Safe)` and native balance from the selected chain RPC. Explorer links are provided. These are point-in-time chain reads, not accounting or valuation.
- **Send:** Safe owners create, inspect, approve and execute a Safe transaction through the Safe interface. The token dashboard does not custody keys or execute a Safe withdrawal.
- **Audit:** underlying token/native transfers are on-chain. A complete treasury ledger needs an event indexer with reorg handling; the current dashboard only displays a bounded token `Transfer` window.
- **Policy:** an asset allowlist, signer threshold, proposal limits, approvals and withdrawal review policy require owner approval and must be configured in Safe/operations controls, not assumed here.

## Safe validation gate

Before first deposit, independently confirm on the exact chain: Safe is officially supported; deployed singleton/proxy-factory version and bytecode; Safe address; owner set and threshold; signer recovery; Safe Transaction Service availability or fallback workflow; and explorer verification. A web UI accepting an address is not proof of a valid Safe. Safe network/version support can change; verify against current official Safe documentation at release time.

## Future extension

A self-hosted or official Safe Transaction Service may provide proposal/confirmation status if its endpoint, chain support, authentication, rate limits and freshness are verified. Until then, pending multisig transactions are explicitly unavailable in the dashboard and operators use Safe's own interface. No bespoke multisig algorithm is planned.
