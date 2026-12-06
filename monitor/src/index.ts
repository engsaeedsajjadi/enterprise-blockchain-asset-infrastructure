import { createPublicClient, http } from "viem";
import { loadConfig } from "./config";
import { Monitor } from "./monitor";
import { ConsoleNotifier, TelegramNotifier, type Notifier } from "./notify";
import { loadState } from "./state";

/**
 * Network monitor with Telegram alerts.
 *
 *   RPC_URL=... TELEGRAM_BOT_TOKEN=... TELEGRAM_CHAT_ID=... npm run monitor
 *   npm run monitor -- --once      (one round, then exit; for cron or checks)
 */
async function main(): Promise<void> {
  const once = process.argv.includes("--once");
  const rpcUrl = process.env.RPC_URL;
  if (!rpcUrl) throw new Error("RPC_URL is required");

  const probe = createPublicClient({ transport: http(rpcUrl) });
  const config = loadConfig(await probe.getChainId());
  const client = createPublicClient({ transport: http(config.rpcUrl, { retryCount: 3 }) });

  const notifier: Notifier = config.telegram
    ? new TelegramNotifier(
        config.telegram.botToken,
        config.telegram.chatId,
        config.explorerUrl,
        config.network,
        config.telegram.apiBase,
      )
    : new ConsoleNotifier(config.explorerUrl, config.network);
  if (!config.telegram) {
    console.warn("TELEGRAM_BOT_TOKEN/TELEGRAM_CHAT_ID not set: alerts are printed only.");
  }

  const monitor = new Monitor(config, client, notifier, loadState(config.stateFile));
  await monitor.init();
  console.log(`Monitoring ${config.network}: token ${config.addresses.token}`);

  let stopping = false;
  for (const signal of ["SIGINT", "SIGTERM"] as const) {
    process.on(signal, () => {
      stopping = true;
      console.log("stopping after this round");
    });
  }

  do {
    const sent = await monitor.tick();
    if (sent.length > 0) console.log(`${new Date().toISOString()} sent ${sent.length} alert(s)`);
    if (once || stopping) break;
    await new Promise((resolve) => setTimeout(resolve, config.pollIntervalMs));
  } while (!stopping);
}

main().catch((error) => {
  console.error(error instanceof Error ? error.message : error);
  process.exit(1);
});
