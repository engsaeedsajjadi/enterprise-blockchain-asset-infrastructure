# Network configuration

## Supported by the current EVM read adapter

| Key | Chain | Chain ID | Explorer | Runtime RPC variable | Release posture |
|---|---|---:|---|---|---|
| `bsc-testnet` | BNB Smart Chain Testnet | 97 | `https://testnet.bscscan.com` | `BSC_TESTNET_RPC_URL` | Default engineering target; use test assets |
| `bsc-mainnet` | BNB Smart Chain Mainnet | 56 | `https://bscscan.com` | `BSC_MAINNET_RPC_URL` | Not deployed/approved; mainnet writes disabled unless explicitly enabled |

The BNB Chain official wallet configuration page documents BSC Testnet chain ID 97 and Mainnet 56 and publishes example RPC endpoints. This project deliberately requires an operator-provided RPC URL rather than embedding a provider credential or silently falling back to an arbitrary endpoint. Explorer URLs and chain IDs are public metadata; verify against official BNB Chain documentation before a release.

## Third-party contracts used

| Contract | BSC Mainnet (56) | BSC Testnet (97) | Source |
|---|---|---|---|
| PancakeSwap V2 Factory | `0xcA143Ce32Fe78f1f7019d7d551a6402fC5350c73` | `0x6725F303b657a9451d8BA641348b6761A6CC7a17` | developer.pancake.xyz/contracts/v2/addresses |
| PancakeSwap V2 Router | `0x10ED43C718714eb63d5aA57B78B54704E256024E` | `0xD99D1c33F9fC3444f8101754aBC46c52416550D1` | same |
| USDT (BSC-USD, 18 decimals) | `0x55d398326f99059fF775485246999027B3197955` | none official; config value or a labelled test token | Tether |
| Safe v1.4.1 (SafeL2, factory, fallback handler) | see `TREASURY_SPECIFICATION.md` | same addresses | safe-global/safe-deployments 1.37.68 |

These are pinned in `contracts/libraries/BscAddresses.sol` and `SafeV141.sol`.

## Environment

See `.env.example`. Configure RPC URL, token address and treasury Safe address separately per network. RPC values are server-only. The `/api/v1/networks` response reveals whether values exist but never reveals an RPC URL. Never use `NEXT_PUBLIC_*` for authenticated/private RPC URLs.

`ALLOW_MAINNET_WRITES=true` is an explicit server-side feature gate and defaults to false. It does not deploy contracts or authorize an owner-approved release. Do not enable it merely to test the UI.

## Wallet behavior

The dashboard requests accounts only after an operator clicks Connect. It supports injected EIP-1193 wallets; a WalletConnect-compatible provider can be used if the host wallet/browser injects it. Native QR pairing is deferred pending a separate security review. It detects the selected chain and invokes `wallet_switchEthereumChain` for 97 or 56 when requested by the operator. It does not silently add a network with a hardcoded RPC URL. If the wallet does not know the chain, add it through the wallet using current official BNB documentation, then retry.

## TRON (not in the client's requirements; not supported)

TRON is a separate phase. Before claiming compatibility: select TRON testnet (currently Shasta or another officially designated environment after verification), confirm TVM compiler/EVM compatibility constraints, build a TRC-20-specific contract, use TronLink/TronWeb, configure TronGrid or another approved provider, handle TRON resource fees/energy/bandwidth and transaction IDs, verify on the correct TRON explorer, and run testnet integration/security tests. BSC chain IDs, Safe assumptions and wallet switch calls must not be reused. No TRON environment variable currently enables TRON functionality.

## Source references

- BNB Chain official wallet configuration: <https://docs.bnbchain.org/bnb-smart-chain/developers/wallet-configuration/>
- Safe supported-network matrix: <https://docs.safe.global/advanced/smart-account-supported-networks>
- OpenZeppelin Contracts v5 documentation: <https://docs.openzeppelin.com/contracts/5.x/>

Recheck network parameters and Safe deployment support at the time of deployment; chain/provider configuration is operationally mutable.
