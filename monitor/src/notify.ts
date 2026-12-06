import type { Alert } from "./rules";

export interface Notifier {
  send(alert: Alert): Promise<void>;
}

const ICONS = { critical: "🚨", warning: "⚠️", info: "ℹ️" } as const;

function escapeHtml(text: string): string {
  return text.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;");
}

/** Telegram HTML message for one alert. */
export function formatAlert(alert: Alert, explorerUrl: string, network: string): string {
  const lines = [
    `${ICONS[alert.severity]} <b>${escapeHtml(alert.title)}</b>`,
    `<i>${escapeHtml(network)} · ${alert.severity}</i>`,
    ...alert.details.map((d) => escapeHtml(d)),
  ];
  if (alert.txHash) {
    lines.push(`<a href="${explorerUrl}/tx/${alert.txHash}">View transaction</a>`);
  }
  return lines.join("\n");
}

type FetchLike = (url: string, init: RequestInit) => Promise<Response>;

/** Sends alerts through the Telegram Bot API, retrying on rate limits and network errors. */
export class TelegramNotifier implements Notifier {
  constructor(
    private readonly botToken: string,
    private readonly chatId: string,
    private readonly explorerUrl: string,
    private readonly network: string,
    private readonly apiBase = "https://api.telegram.org",
    private readonly fetchFn: FetchLike = fetch,
    private readonly sleep = (ms: number) => new Promise((r) => setTimeout(r, ms)),
  ) {}

  async send(alert: Alert): Promise<void> {
    const body = JSON.stringify({
      chat_id: this.chatId,
      text: formatAlert(alert, this.explorerUrl, this.network),
      parse_mode: "HTML",
      disable_web_page_preview: true,
    });
    const url = `${this.apiBase}/bot${this.botToken}/sendMessage`;

    for (let attempt = 1; attempt <= 4; attempt++) {
      try {
        const response = await this.fetchFn(url, {
          method: "POST",
          headers: { "content-type": "application/json" },
          body,
        });
        if (response.ok) return;
        const payload = (await response.json().catch(() => ({}))) as {
          parameters?: { retry_after?: number };
          description?: string;
        };
        if (response.status === 429 && attempt < 4) {
          await this.sleep((payload.parameters?.retry_after ?? 1) * 1000);
          continue;
        }
        // The bot token is part of the URL, so it is never included in errors.
        throw new Error(`Telegram returned ${response.status}: ${payload.description ?? "error"}`);
      } catch (error) {
        if (attempt === 4) throw error;
        await this.sleep(attempt * 1000);
      }
    }
  }
}

/** Fallback when Telegram is not configured: prints alerts to the console. */
export class ConsoleNotifier implements Notifier {
  constructor(private readonly explorerUrl: string, private readonly network: string) {}

  async send(alert: Alert): Promise<void> {
    const text = formatAlert(alert, this.explorerUrl, this.network).replace(/<[^>]+>/g, "");
    console.log(`\n${text}`);
  }
}
