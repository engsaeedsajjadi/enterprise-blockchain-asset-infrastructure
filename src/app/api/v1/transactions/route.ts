import { parseNetworkKey, readDashboard } from "@/lib/blockchain";

export const dynamic = "force-dynamic";
export const revalidate = 0;

const noStore = { "Cache-Control": "no-store, max-age=0" };

export async function GET(request: Request) {
  const url = new URL(request.url);
  const network = parseNetworkKey(url.searchParams.get("network"));
  if (!network) {
    return Response.json(
      { error: "Unsupported network. Use bsc-testnet or bsc-mainnet." },
      { status: 400, headers: noStore },
    );
  }

  try {
    const dashboard = await readDashboard(network);
    return Response.json(
      {
        network: dashboard.network.key,
        status: dashboard.history.status,
        lookbackBlocks: dashboard.history.lookbackBlocks,
        fromBlock: dashboard.history.fromBlock,
        toBlock: dashboard.history.toBlock,
        message: dashboard.history.message ?? dashboard.message,
        items: dashboard.history.items,
      },
      { headers: noStore },
    );
  } catch {
    console.warn(`Transfer history RPC read failed for ${network}.`);
    return Response.json(
      { error: "The configured chain provider is currently unavailable." },
      { status: 502, headers: noStore },
    );
  }
}
