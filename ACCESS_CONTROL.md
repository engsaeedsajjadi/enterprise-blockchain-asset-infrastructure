# Access control model

## On-chain authority

`DigitalAssetToken` uses OpenZeppelin `AccessControlDefaultAdminRules`. Roles are managed on-chain; the dashboard may display `hasRole` for the connected address but is never an authorization boundary.

| Role | Grants | Not granted | Admin / safeguards |
|---|---|---|---|
| `DEFAULT_ADMIN_ROLE` | Grant/revoke other roles; schedule and accept a delayed default-admin transfer under OpenZeppelin rules | Direct mint/pause unless it also holds those roles | Unique holder; use a verified multi-owner Safe; constructor delay is two days; protect role changes with Safe threshold |
| `MINTER_ROLE` | Mint to a valid recipient up to fixed max supply | Change cap/metadata, grant roles, pause, confiscate tokens | Grant/revoke by default admin; separate issuance Safe is intended |
| `PAUSER_ROLE` | Pause/unpause token updates | Mint, change roles, seize assets, bypass Safe | Grant/revoke by default admin; separate incident-response Safe is intended |
| Holder / approved spender | Burn own tokens; burnFrom within allowance | Force-burn another balance without approval | ERC-20 balance/allowance checks |
| Auditor / viewer | Read public state/logs | No privileged write role | No on-chain role is needed for a read-only reviewer |

No `BURNER_ROLE`, `TREASURY_MANAGER_ROLE` or `OPERATOR_ROLE` is included: no approved use case needs privileged token seizure, a second treasury withdrawal authority or an off-chain power. `AUDITOR_ROLE` is omitted because it grants no useful restriction over public chain data.

## Provisioning and revocation

1. Create and independently validate distinct Safe accounts (or explicitly approved Safe governance) before deployment.
2. Constructor assigns default admin, minter and pauser addresses; required role addresses are nonzero and pairwise distinct in the candidate implementation.
3. Default admin uses `grantRole` / `revokeRole` on-chain through its Safe. Revoke stale roles immediately after reviewing pending transactions and operational impact.
4. Default-admin rotation is delayed/two-step under OpenZeppelin's `AccessControlDefaultAdminRules`; inspect pending admin and delay before accepting. Lost-admin recovery is not provided by a backdoor.
5. Store approvals, transaction hashes, identities and review evidence in the organization's external change log; events alone do not establish business approval.

## Least privilege and key custody

Use independent hardware-backed signers, separate operational Safe thresholds, least-privileged membership and tested recovery. Never share one EOA key across admin/minter/pause duties. No private key, seed phrase, RPC credential or deployment secret belongs in source, CI logs, browser code or docs. The server does not hold transaction keys.

## Enforcement in deployment scripts

The policy above is enforced in code, not only documented. `script/DeployToken.s.sol` refuses to deploy unless the administrator, minter and pauser are each a Safe v1.4.1 account (pinned code hash) with a threshold of at least 2, the canonical fallback handler, no modules and no guard. `script/VerifyContracts.s.sol` re-checks after deployment that each Safe holds only its own role, the treasury Safe holds none, the deployer holds none and no administrator transfer is pending. Role holders cannot be enumerated on-chain, so the full `RoleGranted`/`RoleRevoked` event history must also be reviewed.
