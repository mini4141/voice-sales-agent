export interface Merchant {
  id: number;
  name: string;
  shop_url: string | null;
  persona: { name: string; tone: string; language: string };
  allowed_origins: string[];
  widget_key: string;
  shopify_connected: boolean;
  crawl: { id: string; status: string; found: number; indexed: number; error?: string } | null;
  catalogue: { total: number; indexed: number } | null;
}

export interface Funnel {
  funnel: { conversations: number; with_recommendation: number; add_to_cart: number; checkout_started: number };
  avg_turns: number;
  top_queries: { query: string; count: number }[];
}

export interface ConversationRow {
  id: string;
  started_at: string;
  turns: number;
  recommendations_shown: number;
  add_to_cart: number;
  checkout_started: number;
  first_query: string | null;
}

export interface Transcript extends ConversationRow {
  messages: { role: string; content: string; tool_calls: { name: string }[] | null; at: string }[];
}

export interface Product {
  id: number;
  title: string;
  price_minor: number;
  currency: string;
  category: string;
  in_stock: boolean;
  url: string;
}

export const yen = (minor: number, currency = "JPY") => (currency === "JPY" ? "¥" : currency + " ") + minor.toLocaleString("en-US");
