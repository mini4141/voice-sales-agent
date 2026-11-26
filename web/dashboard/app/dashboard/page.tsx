import Link from "next/link";
import { FunnelPanel } from "@/components/FunnelPanel";
import { Shell } from "@/components/Shell";
import { bff, rangeStart } from "@/lib/api";
import type { ConversationRow, Funnel, Merchant } from "@/lib/types";

export const dynamic = "force-dynamic"; // server-rendered on every request

export default async function Dashboard() {
  const [merchant, funnel, convs] = await Promise.all([
    bff<Merchant>("/api/merchant"),
    bff<Funnel>(`/api/analytics/funnel?from=${encodeURIComponent(rangeStart("24h"))}`),
    bff<{ conversations: ConversationRow[] }>("/api/conversations"),
  ]);
  return (
    <Shell title={`${merchant.name}: conversation analytics`}>
      <FunnelPanel initial={funnel} />
      <div className="panel">
        <h2>Recent conversations</h2>
        <table data-testid="conversations">
          <thead><tr><th>Started</th><th>First question</th><th>Turns</th><th>Recs</th><th>Cart</th><th>Checkout</th></tr></thead>
          <tbody>
            {convs.conversations.map((c) => (
              <tr key={c.id}>
                <td><Link href={`/conversations/${c.id}`}>{new Date(c.started_at).toLocaleString("en-GB", { timeZone: "UTC" })} UTC</Link></td>
                <td>{c.first_query ?? "—"}</td><td>{c.turns}</td><td>{c.recommendations_shown}</td><td>{c.add_to_cart}</td><td>{c.checkout_started ? "yes" : "no"}</td>
              </tr>
            ))}
          </tbody>
        </table>
      </div>
      <div className="panel">
        <h2>Your widget</h2>
        <p>Key: <code>{merchant.widget_key}</code> · Catalogue: {merchant.catalogue?.indexed ?? 0} products indexed</p>
      </div>
    </Shell>
  );
}
