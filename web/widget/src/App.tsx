import { useEffect, useRef, useState } from "react";
import { useStore } from "zustand";
import type { Api } from "./api";
import type { WidgetStore } from "./store";
import { ProductCard, formatPrice } from "./components/ProductCard";
import { listen, speak, voiceSupported } from "./voice";

export function App({ store, api }: { store: WidgetStore; api: Api }) {
  const s = useStore(store);
  const [text, setText] = useState("");
  const stopRef = useRef<() => void>(() => {});
  const endRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    void s.init();
    // eslint-disable-next-line react-hooks/exhaustive-deps
  }, []);
  useEffect(() => endRef.current?.scrollIntoView?.({ block: "end" }), [s.messages, s.open]);

  const submit = (t: string, viaVoice = false) => {
    setText("");
    void s.send(t, viaVoice ? { speak: (reply) => void speak(api, s.config, reply) } : undefined);
  };

  const toggleMic = () => {
    if (s.listening) return stopRef.current();
    s.setListening(true);
    stopRef.current = listen(s.config, (t) => submit(t, true), () => s.setListening(false));
  };

  return (
    <>
      <button className="launcher" data-testid="vsa-launcher" onClick={s.toggle} aria-label="Open shopping assistant">
        {s.open ? "×" : "Chat"}
      </button>
      {s.open && (
        <section className="panel" aria-label="Shopping assistant">
          <header>
            <strong>{s.config?.name ?? "Assistant"}</strong>
            <button data-testid="vsa-cart-toggle" onClick={s.toggleCart}>
              Cart (<span data-testid="vsa-cart-count">{s.cart.count}</span>)
            </button>
          </header>
          <div className="messages" data-testid="vsa-messages">
            {s.messages.map((m) => (
              <div key={m.id} className={`msg ${m.role}`} data-testid={`vsa-msg-${m.role}`}>
                <div className="bubble">{m.text || "…"}</div>
                {m.cards?.map((c) => <ProductCard key={c.id} card={c} onAdd={(card) => void s.addToCart(card)} />)}
              </div>
            ))}
            <div ref={endRef} />
          </div>
          {s.cartOpen && (
            <aside className="drawer" data-testid="vsa-cart">
              <h4>Your cart</h4>
              {s.cart.items.length === 0 && <p>Your cart is empty.</p>}
              {s.cart.items.map((i) => (
                <div key={i.product_id} className="line">
                  <span>{i.qty} × {i.title}</span>
                  <span>{formatPrice(i.price_minor * i.qty, i.currency)}</span>
                </div>
              ))}
              <div className="line total"><span>Total</span><span>{formatPrice(s.cart.total_minor, "JPY")}</span></div>
            </aside>
          )}
          <form className="composer" onSubmit={(e) => { e.preventDefault(); submit(text); }}>
            {voiceSupported() && (
              <button type="button" data-testid="vsa-mic" className={s.listening ? "mic on" : "mic"} onClick={toggleMic} aria-label="Speak">
                {s.listening ? "● Listening" : "Mic"}
              </button>
            )}
            <input data-testid="vsa-input" value={text} onChange={(e) => setText(e.target.value)} placeholder="Ask about products…" disabled={s.busy} />
            <button type="submit" data-testid="vsa-send" disabled={s.busy || !text.trim()}>Send</button>
          </form>
        </section>
      )}
    </>
  );
}
