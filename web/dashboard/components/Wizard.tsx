"use client";

import { useAtom } from "jotai";
import { useRouter } from "next/navigation";
import { useState } from "react";
import { wizardAtom } from "@/lib/atoms";
import { call } from "@/lib/client";

export function Wizard() {
  const [w, setW] = useAtom(wizardAtom);
  const router = useRouter();
  const [error, setError] = useState("");
  const [busy, setBusy] = useState(false);
  const set = (patch: Partial<typeof w>) => setW({ ...w, ...patch });

  async function finish() {
    setBusy(true);
    setError("");
    try {
      const shopify = w.source === "shopify";
      await call("PATCH", "/api/merchant", {
        shop_url: shopify ? w.shopifyDomain : w.shopUrl,
        shopify_token: shopify ? w.shopifyToken : undefined,
        persona: { name: w.personaName, tone: w.tone, language: w.language },
        allowed_origins: w.origins.split("\n").map((s) => s.trim()).filter(Boolean),
      });
      await call("POST", "/api/merchant/crawl", { source: w.source });
      router.push("/onboarding/progress");
    } catch (e) {
      setError((e as Error).message);
      setBusy(false);
    }
  }

  return (
    <div className="panel" data-testid="wizard">
      <div className="steps">
        {[1, 2, 3].map((n) => <span key={n} className={w.step === n ? "on" : ""}>Step {n}</span>)}
      </div>

      {w.step === 1 && (
        <>
          <h2>1. Your shop</h2>
          <label><input type="radio" style={{ width: "auto" }} checked={w.source === "crawl"} onChange={() => set({ source: "crawl" })} /> Learn from my shop URL</label>
          <label><input type="radio" style={{ width: "auto" }} checked={w.source === "shopify"} onChange={() => set({ source: "shopify" })} /> Connect Shopify (mock)</label>
          {w.source === "crawl" ? (
            <>
              <label htmlFor="shop_url">Shop URL</label>
              <input id="shop_url" value={w.shopUrl} onChange={(e) => set({ shopUrl: e.target.value })} placeholder="http://demo-shop/" />
            </>
          ) : (
            <>
              <label htmlFor="shop_domain">Shopify domain</label>
              <input id="shop_domain" value={w.shopifyDomain} onChange={(e) => set({ shopifyDomain: e.target.value })} />
              <label htmlFor="shop_token">Admin API access token</label>
              <input id="shop_token" type="password" value={w.shopifyToken} onChange={(e) => set({ shopifyToken: e.target.value })} />
            </>
          )}
        </>
      )}

      {w.step === 2 && (
        <>
          <h2>2. Widget persona</h2>
          <label htmlFor="persona_name">Assistant name</label>
          <input id="persona_name" value={w.personaName} onChange={(e) => set({ personaName: e.target.value })} />
          <label htmlFor="tone">Tone</label>
          <select id="tone" value={w.tone} onChange={(e) => set({ tone: e.target.value })}>
            <option>friendly</option><option>professional</option><option>playful</option>
          </select>
          <label htmlFor="language">Language</label>
          <select id="language" value={w.language} onChange={(e) => set({ language: e.target.value as "en" | "ja" })}>
            <option value="en">English</option><option value="ja">日本語</option>
          </select>
        </>
      )}

      {w.step === 3 && (
        <>
          <h2>3. Allowed origins</h2>
          <p>Only these sites may load the widget (one per line).</p>
          <label htmlFor="origins">Origins</label>
          <textarea id="origins" rows={4} value={w.origins} onChange={(e) => set({ origins: e.target.value })} placeholder="http://localhost:8088" />
        </>
      )}

      {error && <p className="err" role="alert">{error}</p>}
      <div className="row" style={{ marginTop: 16 }}>
        {w.step > 1 && <button className="ghost" onClick={() => set({ step: (w.step - 1) as 1 | 2 })}>Back</button>}
        {w.step < 3 && <button className="primary" data-testid="next" onClick={() => set({ step: (w.step + 1) as 2 | 3 })}>Next</button>}
        {w.step === 3 && <button className="primary" data-testid="finish" disabled={busy} onClick={finish}>Start learning my shop</button>}
      </div>
    </div>
  );
}
