"use client";

import Link from "next/link";
import { useEffect, useState } from "react";
import { call } from "@/lib/client";
import type { Merchant } from "@/lib/types";

/** Server-rendered first paint, then polls the BFF every second until the crawl finishes. */
export function CrawlProgress({ initial }: { initial: Merchant }) {
  const [m, setM] = useState(initial);
  const status = m.crawl?.status ?? "queued";
  const done = status === "done";

  useEffect(() => {
    if (done || status === "failed") return;
    const t = setInterval(async () => setM(await call<Merchant>("GET", "/api/merchant")), 1000);
    return () => clearInterval(t);
  }, [done, status]);

  const snippet = `<script src="/widget.js" data-key="${m.widget_key}" data-api="https://YOUR-API-HOST"></script>`;
  return (
    <>
      <div className="panel">
        <h2>Crawl status: <span data-testid="crawl-status">{status}</span></h2>
        <p data-testid="crawl-found">{m.crawl?.found ?? 0} products found</p>
        {done && <p data-testid="crawl-result"><strong>{m.crawl?.indexed} products indexed</strong></p>}
        {status === "failed" && <p className="err">{m.crawl?.error}</p>}
        <div className="bar"><div style={{ width: done ? "100%" : `${Math.min(95, (m.crawl?.found ?? 0) * 2.4)}%` }} /></div>
      </div>
      {done && (
        <div className="panel">
          <h2>Add the widget to your shop</h2>
          <p>Widget key: <code data-testid="widget-key">{m.widget_key}</code></p>
          <pre>{snippet}</pre>
          <Link className="primary" href="/dashboard">Go to analytics</Link>
        </div>
      )}
    </>
  );
}
