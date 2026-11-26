import Link from "next/link";
import { Shell } from "@/components/Shell";
import { bff } from "@/lib/api";
import type { Transcript } from "@/lib/types";

export const dynamic = "force-dynamic";

export default async function ConversationPage({ params }: { params: Promise<{ id: string }> }) {
  const { id } = await params;
  const t = await bff<Transcript>(`/api/conversations/${id}`);
  return (
    <Shell title="Transcript">
      <p><Link href="/dashboard">← Back to analytics</Link></p>
      <div className="panel" data-testid="transcript">
        <p>{t.turns} turns · {t.recommendations_shown} recommendations · {t.add_to_cart} add-to-cart · checkout {t.checkout_started ? "started" : "not started"}</p>
        {t.messages.map((m, i) => (
          <div key={i} className={`msg ${m.role}`}>
            {m.content}
            {m.tool_calls && m.tool_calls.length > 0 && <div className="tools">tools: {m.tool_calls.map((c) => c.name).join(" → ")}</div>}
          </div>
        ))}
      </div>
    </Shell>
  );
}
