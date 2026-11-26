"use client";

import { useAtom } from "jotai";
import { useEffect, useRef } from "react";
import { useState } from "react";
import { type Range, rangeAtom } from "@/lib/atoms";
import { call } from "@/lib/client";
import type { Funnel } from "@/lib/types";

const fromFor = (r: Range) => new Date(Date.now() - { "24h": 864e5, "7d": 7 * 864e5, "30d": 30 * 864e5 }[r]).toISOString();

export function FunnelPanel({ initial }: { initial: Funnel }) {
  const [range, setRange] = useAtom(rangeAtom); // Jotai holds the filter state
  const [data, setData] = useState(initial);
  const first = useRef(true);

  useEffect(() => {
    if (first.current) { first.current = false; if (range === "24h") return; }
    void call<Funnel>("GET", `/api/analytics/funnel?from=${encodeURIComponent(fromFor(range))}`).then(setData);
  }, [range]);

  const f = data.funnel;
  const max = Math.max(f.conversations, 1);
  const steps = [
    ["Conversations", f.conversations, "funnel-conversations"],
    ["With recommendation", f.with_recommendation, "funnel-recommendation"],
    ["Added to cart", f.add_to_cart, "funnel-cart"],
    ["Checkout started", f.checkout_started, "funnel-checkout"],
  ] as const;

  return (
    <div className="panel">
      <div className="row" style={{ justifyContent: "space-between" }}>
        <h2>Conversion funnel</h2>
        <select value={range} onChange={(e) => setRange(e.target.value as Range)} style={{ width: "auto" }} aria-label="Range">
          <option value="24h">Last 24 hours</option><option value="7d">Last 7 days</option><option value="30d">Last 30 days</option>
        </select>
      </div>
      <div className="funnel">
        {steps.map(([label, n, id]) => (
          <div className="stat" key={id}>
            <div className="n" data-testid={id}>{n}</div>
            <div className="l">{label}</div>
            <div className="bar"><div style={{ width: `${(n / max) * 100}%` }} /></div>
          </div>
        ))}
      </div>
      <p>Average turns per conversation: <strong data-testid="avg-turns">{data.avg_turns}</strong></p>
      <h3>Top queries</h3>
      <ul>{data.top_queries.map((q) => <li key={q.query}>{q.query} <em>({q.count})</em></li>)}</ul>
    </div>
  );
}
