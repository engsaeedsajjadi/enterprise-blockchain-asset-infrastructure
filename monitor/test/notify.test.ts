import assert from "node:assert/strict";
import { mkdtempSync, readFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { describe, it } from "node:test";
import { formatAlert, TelegramNotifier } from "../src/notify";
import type { Alert } from "../src/rules";
import { loadState, saveState } from "../src/state";

const ALERT: Alert = {
  severity: "critical",
  key: "k",
  title: "Liquidity <removed> & gone",
  details: ["a < b"],
  txHash: `0x${"12".repeat(32)}`,
};

function response(status: number, body: unknown = {}): Response {
  return new Response(JSON.stringify(body), { status });
}

describe("formatAlert", () => {
  it("escapes HTML and links the transaction", () => {
    const text = formatAlert(ALERT, "https://testnet.bscscan.com", "BSC Testnet");
    assert.ok(text.includes("<b>Liquidity &lt;removed&gt; &amp; gone</b>"));
    assert.ok(text.includes("a &lt; b"));
    assert.ok(text.includes(`https://testnet.bscscan.com/tx/${ALERT.txHash}`));
  });
});

describe("TelegramNotifier", () => {
  it("posts HTML to sendMessage for the configured chat", async () => {
    const calls: { url: string; body: Record<string, unknown> }[] = [];
    const notifier = new TelegramNotifier("TOKEN", "-100", "https://x", "net", "https://api", async (url, init) => {
      calls.push({ url, body: JSON.parse(String(init.body)) });
      return response(200, { ok: true });
    });
    await notifier.send(ALERT);
    assert.equal(calls[0]?.url, "https://api/botTOKEN/sendMessage");
    assert.equal(calls[0]?.body.chat_id, "-100");
    assert.equal(calls[0]?.body.parse_mode, "HTML");
  });

  it("waits and retries on rate limiting", async () => {
    const waits: number[] = [];
    let calls = 0;
    const notifier = new TelegramNotifier(
      "TOKEN",
      "1",
      "https://x",
      "net",
      "https://api",
      async () => (++calls === 1 ? response(429, { parameters: { retry_after: 2 } }) : response(200)),
      async (ms) => {
        waits.push(ms);
      },
    );
    await notifier.send(ALERT);
    assert.equal(calls, 2);
    assert.deepEqual(waits, [2000]);
  });

  it("gives up after repeated failures without leaking the bot token", async () => {
    const notifier = new TelegramNotifier(
      "SECRET-TOKEN",
      "1",
      "https://x",
      "net",
      "https://api",
      async () => response(400, { description: "chat not found" }),
      async () => {},
    );
    await assert.rejects(notifier.send(ALERT), (error: Error) => {
      assert.match(error.message, /chat not found/);
      assert.ok(!error.message.includes("SECRET-TOKEN"));
      return true;
    });
  });
});

describe("state", () => {
  it("round-trips bigints and starts empty", () => {
    const dir = mkdtempSync(join(tmpdir(), "monitor-state-"));
    const path = join(dir, "state.json");
    assert.deepEqual(loadState(path), { sentKeys: [], consecutiveFailures: 0 });
    saveState(path, { lastBlock: 123n, lastPoolReserveAsset: 10n ** 30n, sentKeys: ["a"], consecutiveFailures: 0 });
    const loaded = loadState(path);
    assert.equal(loaded.lastBlock, 123n);
    assert.equal(loaded.lastPoolReserveAsset, 10n ** 30n);
    assert.ok(readFileSync(path, "utf8").includes('"123n"'));
  });
});
