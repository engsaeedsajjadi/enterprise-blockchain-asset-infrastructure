import { normalizeWalletAddress, parseNetworkKey, readDashboard } from "@/lib/blockchain";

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

  const rawAddress = url.searchParams.get("address");
  const walletAddress = rawAddress ? normalizeWalletAddress(rawAddress) : null;
  if (rawAddress && !walletAddress) {
    return Response.json(
      { error: "The address query parameter must be a valid EVM address." },
      { status: 400, headers: noStore },
    );
  }

  try {
    const dashboard = await readDashboard(network, walletAddress ?? undefined);
    return Response.json(dashboard, { headers: noStore });
  } catch {
    console.warn(`Dashboard RPC read failed for ${network}.`);
    return Response.json(
      { error: "The configured chain provider is currently unavailable." },
      { status: 502, headers: noStore },
    );
  }
}
