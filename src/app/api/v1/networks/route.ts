import { getNetworkSummaries } from "@/lib/blockchain";

export const dynamic = "force-dynamic";
export const revalidate = 0;

export async function GET() {
  return Response.json(
    { networks: getNetworkSummaries() },
    { headers: { "Cache-Control": "no-store, max-age=0" } },
  );
}
