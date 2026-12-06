# Operations guide

## Monitoring bot

The bot (`monitor/`) watches the deployed system and sends alerts to a Telegram chat.

### Set up Telegram

1. In Telegram, message **@BotFather**, send `/newbot`, and keep the bot token it returns. Treat it as a secret.
2. Add the bot to the group (or open a private chat with it) and send any message.
3. Open `https://api.telegram.org/bot<TOKEN>/getUpdates` in a browser and copy `chat.id` (groups have a negative id).

### Run

```bash
npm ci
RPC_URL=https://bsc-testnet-rpc.publicnode.com \
TELEGRAM_BOT_TOKEN=<token> TELEGRAM_CHAT_ID=<chat id> \
npm run monitor
```

Contract addresses are read from `deployments/<chainId>/`. Without the two Telegram variables, alerts are printed to the console. `npm run monitor -- --once` runs one round and exits (for cron). Run it under a process manager (systemd, pm2, Docker restart policy) on a host that is always on.

| Variable | Default | Meaning |
| --- | --- | --- |
| `RPC_URL` | required | BSC RPC; its chain ID selects testnet (97) or mainnet (56) |
| `POLL_INTERVAL_SECONDS` | 30 | Time between rounds |
| `CONFIRMATIONS` | 3 | Blocks to wait before reading events |
| `LARGE_TRANSFER_TOKENS` | 10000000 | Transfers at or above this many tokens are reported |
| `POOL_DROP_PERCENT` | 20 | Drop of the pool's USDT side that triggers a warning |
| `UNLOCK_WARNING_DAYS` | 30 | Warn this many days before a lock releases |
| `MIN_TREASURY_THRESHOLD` | from config (3) | Safe threshold below which the bot alerts |
| `STATE_FILE` | `monitor/state/<chainId>.json` | Checkpoint; keep it on persistent storage |
| `START_BLOCK` | latest | First block to scan on the very first run |

### Alerts

| Severity | Alert |
| --- | --- |
| Critical | Liquidity removed from the pool; liquidity or reserve lock released; locked LP or reserve decreased; reserve below minimum; Safe owner, threshold, module, guard or fallback handler changed; threshold below policy; module or guard present; contract code changed; total supply changed; large outflow from the treasury |
| Warning | Any outflow from the treasury; large transfer; large sell into the pool; pool USDT side dropped past the threshold; lock releases within 30 days; failed Safe transaction; bot unable to read the chain for 5 rounds |
| Info | Liquidity added; Safe executed a transaction; daily status (supply, treasury, reserve vs minimum, backing per token, pool, LP locked, lock countdowns, Safe threshold) |

Each alert is sent once. If Telegram is unreachable, the round is retried and no block is skipped.

## Routine checks

- Weekly: `forge script script/VerifyContracts.s.sol --rpc-url <rpc>`; it must print "All verification checks passed".
- Before each lock's release date: decide with the Safe owners what to do with the released LP or reserve, and record it.
- Keep the Safe owners list current; replacing an owner needs the threshold of signatures.

## Incident response

1. A critical alert arrives: open the linked transaction on BscScan.
2. If treasury assets are at risk, Safe owners coordinate in the Safe interface; a pending malicious transaction can be replaced by an owner-approved transaction with the same nonce.
3. Record what happened, the transactions involved and the decision taken.

The token itself cannot be paused or changed by anyone; responses act on the treasury, not on holders.
