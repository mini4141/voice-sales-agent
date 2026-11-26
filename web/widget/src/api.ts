export interface Card {
  id: number;
  title: string;
  price_minor: number;
  currency: string;
  image_url: string;
  url: string;
  reason?: string;
}

export interface CartItem {
  product_id: number;
  title: string;
  price_minor: number;
  currency: string;
  image_url: string;
  qty: number;
}

export interface Cart {
  items: CartItem[];
  count: number;
  total_minor: number;
}

export interface WidgetConfig {
  name: string;
  language: string;
  greeting: string;
  tts_provider: "browser" | "polly";
}

export type StreamEvent =
  | { type: "token"; text: string }
  | { type: "cards"; cards: Card[] }
  | { type: "cart"; cart: Cart }
  | { type: "tool"; name: string }
  | { type: "error"; error: string }
  | { type: "done" };

export interface Api {
  config(): Promise<WidgetConfig>;
  startConversation(): Promise<string>;
  sendMessage(conversationId: string, text: string, onEvent: (e: StreamEvent) => void): Promise<void>;
  addToCart(conversationId: string, productId: number): Promise<Cart>;
  tts(text: string): Promise<string>;
}

/** Parses an SSE byte stream into events. */
export async function readSse(body: ReadableStream<Uint8Array>, onEvent: (e: StreamEvent) => void): Promise<void> {
  const reader = body.getReader();
  const decoder = new TextDecoder();
  let buf = "";
  for (;;) {
    const { value, done } = await reader.read();
    if (done) break;
    buf += decoder.decode(value, { stream: true });
    let idx: number;
    while ((idx = buf.indexOf("\n\n")) >= 0) {
      const frame = buf.slice(0, idx);
      buf = buf.slice(idx + 2);
      const event = /^event: (.*)$/m.exec(frame)?.[1];
      const data = /^data: (.*)$/m.exec(frame)?.[1];
      if (!event || !data) continue;
      const json = JSON.parse(data);
      if (event === "cart") onEvent({ type: "cart", cart: json });
      else onEvent({ type: event, ...json } as StreamEvent);
    }
  }
}

export function createApi(base: string, key: string): Api {
  const root = `${base.replace(/\/$/, "")}/w/${key}`;
  const json = async <T>(path: string, init?: RequestInit): Promise<T> => {
    const res = await fetch(root + path, { headers: { "Content-Type": "application/json" }, ...init });
    if (!res.ok) throw new Error(`${path}: ${res.status}`);
    return res.json() as Promise<T>;
  };
  return {
    config: () => json<WidgetConfig>("/config"),
    startConversation: async () => (await json<{ id: string }>("/conversations", { method: "POST", body: "{}" })).id,
    async sendMessage(id, text, onEvent) {
      const res = await fetch(`${root}/conversations/${id}/messages`, {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ text }),
      });
      if (!res.ok || !res.body) throw new Error(`message: ${res.status}`);
      await readSse(res.body, onEvent);
    },
    addToCart: (id, productId) => json<Cart>(`/cart/${id}`, { method: "POST", body: JSON.stringify({ product_id: productId, qty: 1 }) }),
    tts: async (text) => (await json<{ audio_url: string }>("/tts", { method: "POST", body: JSON.stringify({ text }) })).audio_url,
  };
}
