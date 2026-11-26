import { create } from "zustand";
import type { Api, Card, Cart, WidgetConfig } from "./api";

export interface ChatMessage {
  id: number;
  role: "user" | "assistant";
  text: string;
  cards?: Card[];
}

export interface WidgetState {
  open: boolean;
  cartOpen: boolean;
  busy: boolean;
  listening: boolean;
  config: WidgetConfig | null;
  conversationId: string | null;
  messages: ChatMessage[];
  cart: Cart;
  toggle(): void;
  toggleCart(): void;
  setListening(v: boolean): void;
  init(): Promise<void>;
  send(text: string, opts?: { speak?: (text: string) => void }): Promise<void>;
  addToCart(card: Card): Promise<void>;
}

const emptyCart: Cart = { items: [], count: 0, total_minor: 0 };
let nextId = 1;

/** Zustand store factory; the API client is injected so the store can be tested without a network. */
export const createWidgetStore = (api: Api) =>
  create<WidgetState>()((set, get) => ({
    open: false,
    cartOpen: false,
    busy: false,
    listening: false,
    config: null,
    conversationId: null,
    messages: [],
    cart: emptyCart,

    toggle: () => set((s) => ({ open: !s.open })),
    toggleCart: () => set((s) => ({ cartOpen: !s.cartOpen })),
    setListening: (listening) => set({ listening }),

    async init() {
      const config = await api.config();
      set({ config, messages: [{ id: nextId++, role: "assistant", text: config.greeting }] });
    },

    async send(text, opts) {
      if (!text.trim() || get().busy) return;
      set((s) => ({ busy: true, messages: [...s.messages, { id: nextId++, role: "user", text }] }));
      try {
        let id = get().conversationId;
        if (!id) {
          id = await api.startConversation();
          set({ conversationId: id });
        }
        const replyId = nextId++;
        set((s) => ({ messages: [...s.messages, { id: replyId, role: "assistant", text: "" }] }));
        const patch = (fn: (m: ChatMessage) => ChatMessage) =>
          set((s) => ({ messages: s.messages.map((m) => (m.id === replyId ? fn(m) : m)) }));
        let full = "";
        await api.sendMessage(id, text, (e) => {
          if (e.type === "token") {
            full += e.text;
            patch((m) => ({ ...m, text: m.text + e.text }));
          } else if (e.type === "cards") patch((m) => ({ ...m, cards: e.cards }));
          else if (e.type === "cart") set({ cart: e.cart });
          else if (e.type === "error") patch((m) => ({ ...m, text: "Sorry, something went wrong. Please try again." }));
        });
        if (full && opts?.speak) opts.speak(full);
      } catch {
        set((s) => ({ messages: [...s.messages, { id: nextId++, role: "assistant", text: "Sorry, I could not reach the shop assistant." }] }));
      } finally {
        set({ busy: false });
      }
    },

    async addToCart(card) {
      const id = get().conversationId ?? (await api.startConversation());
      set({ conversationId: id });
      const cart = await api.addToCart(id, card.id);
      set({ cart });
    },
  }));

export type WidgetStore = ReturnType<typeof createWidgetStore>;
