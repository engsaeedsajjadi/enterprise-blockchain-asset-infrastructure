# Network configuration

## Supported by the current EVM read adapter

| Key | Chain | Chain ID | Explorer | Runtime RPC variable | Release posture |
|---|---|---:|---|---|---|
| `bsc-testnet` | BNB Smart Chain Testnet | 97 | `https://testnet.bscscan.com` | `BSC_TESTNET_RPC_URL` | Default engineering target; use test assets |
| `bsc-mainnet` | BNB Smart Chain Mainnet | 56 | `https://bscscan.com` | `BSC_MAINNET_RPC_URL` | Not deployed/approved; mainnet writes disabled unless explicitly enabled |

The BNB Chain official wallet configuration page documents BSC Testnet chain ID 97 and Mainnet 56 and publishes example RPC endpoints. This project deliberately requires an operator-provided RPC URL rather than embedding a provider credential or silently falling back to an arbitrary endpoint. Explorer URLs and chain IDs are public metadata; verify against official BNB Chain documentation before a release.

## Environment

See `.env.example`. Configure RPC URL, token address and treasury Safe address separately per network. RPC values are server-only. The `/api/v1/networks` response reveals whether values exist but never reveals an RPC URL. Never use `NEXT_PUBLIC_*` for authenticated/private RPC URLs.

`ALLOW_MAINNET_WRITES=true` is an explicit server-side feature gate and defaults to false. It does not deploy contracts or authorize an owner-approved release. Do not enable it merely to test the UI.

## Wallet behavior

The dashboard requests accounts only after an operator clicks Connect. It supports injected EIP-1193 wallets; a WalletConnect-compatible provider can be used if the host wallet/browser injects it. Native QR pairing is deferred pending a separate security review. It detects the selected chain and invokes `wallet_switchEthereumChain` for 97 or 56 when requested by the operator. It does not silently add a network with a hardcoded RPC URL. If the wallet does not know the chain, add it through the wallet using current official BNB documentation, then retry.

## TRON (future, not supported by this application)

TRON is a separate phase. Before claiming compatibility: select TRON testnet (currently Shasta or another officially designated environment after verification), confirm TVM compiler/EVM compatibility constraints, build a TRC-20-specific contract, use TronLink/TronWeb, configure TronGrid or another approved provider, handle TRON resource fees/energy/bandwidth and transaction IDs, verify on the correct TRON explorer, and run testnet integration/security tests. BSC chain IDs, Safe assumptions and wallet switch calls must not be reused. No TRON environment variable currently enables TRON functionality.

## Source references

- BNB Chain official wallet configuration: <https://docs.bnbchain.org/bnb-smart-chain/developers/wallet-configuration/>
- Safe supported-network matrix: <https://docs.safe.global/advanced/smart-account-supported-networks>
- OpenZeppelin Contracts v5 documentation: <https://docs.openzeppelin.com/contracts/5.x/>

Recheck network parameters and Safe deployment support at the time of deployment; chain/provider configuration is operationally mutable.
