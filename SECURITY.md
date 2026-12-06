# Security

## Status

- Internal engineering review, automated tests and static analysis only. **No independent security audit has been performed.** Do not describe the system as audited.
- Not yet deployed to BSC Testnet or Mainnet.

## Controls

| Risk | Control |
| --- | --- |
| Unauthorized minting, supply inflation | No mint function exists; `MAX_SUPPLY` checked in the constructor; invariant test over 128,000 random calls; `VerifyContracts` proves the deployed code equals the compiled code |
| Hidden fees, honeypot, blacklist, pause | None exist; fuzz tests confirm recipients receive exactly the amount sent; trading through the AMM is tested |
| Liquidity pulled ("rug pull") | LP tokens minted straight into `LiquidityLock`; no early release path; tested that the deployer holds no LP and that release before 365 days reverts |
| Reserve withdrawn | `ReserveVault` has no owner and no early release; invariant test shows the reserve only grows before release |
| Starting price set by someone else | `DeploySystem` refuses a pair that already has liquidity |
| Treasury key compromise | 3-of-5 Safe; scripts and bot reject or alert on threshold below policy, modules, guards |
| Tampered Safe or AMM contracts | Safe code hashes pinned; PancakeSwap router and factory addresses pinned per chain; mainnet reserve asset must be real USDT |
| Accidental mainnet deployment | Scripts require `CONFIRM_MAINNET=I-UNDERSTAND-THIS-IS-MAINNET` on chain 56 |
| Leaked keys | No keys in the repository or in environment variables; signers from hardware wallets or encrypted keystores; the bot never logs its Telegram token |
| Lock release time typo | Vaults reject release times not in the future or more than 10 years ahead |

## Static analysis

Slither 0.11.6 with `--fail-low` runs in CI on every pull request: 0 findings. Intentional patterns (time comparisons in the locks, "nothing to send" guards, logging) are suppressed in place with the reason written next to them.

## Known limitations

- **Thin liquidity.** A pool with little USDT has a price that moves sharply with small trades. The pool price says nothing about the reserve; the reserve report is the only on-chain statement of backing.
- **Reserve vs supply.** 500 USDT against 10,000,000,000 tokens is 0.00000005 USDT per token. Any material that values the token above what the reserve covers must say so plainly.
- **Owner keys on one machine.** `deploy-testnet.sh` creates all five owner keys on one computer. Acceptable for a testnet trial only.
- **External dependencies.** Safe, PancakeSwap and USDT are third-party contracts; their risks are outside this code.
- The bot is only as available as its host and RPC; it alerts after 5 consecutive failed rounds.

## Reporting

Report suspected vulnerabilities privately to the repository owner. Do not open a public issue for an unpatched vulnerability.
