import { describe, expect, it, vi } from "vitest";
import { fireEvent, render, screen } from "@testing-library/react";
import type { Api, Card } from "./api";
import { createWidgetStore } from "./store";
import { ProductCard } from "./components/ProductCard";

const card: Card = { id: 11, title: "TrailLite 2P Ultralight Tent", price_minor: 27800, currency: "JPY", image_url: "", url: "http://shop/p" };

const fakeApi = (): Api => ({
  config: async () => ({ name: "Aki", language: "en", greeting: "Hi!", tts_provider: "browser" }),
  startConversation: async () => "conv-1",
  sendMessage: async (_id, _text, onEvent) => {
    onEvent({ type: "token", text: "Here you go " });
    onEvent({ type: "cards", cards: [card] });
    onEvent({ type: "done" });
  },
  addToCart: async () => ({
    items: [{ product_id: 11, title: card.title, price_minor: 27800, currency: "JPY", image_url: "", qty: 1 }],
    count: 1,
    total_minor: 27800,
  }),
  tts: async () => "",
});

describe("widget store", () => {
  it("streams a reply with cards and adds a product to the cart", async () => {
    const store = createWidgetStore(fakeApi());
    await store.getState().init();
    await store.getState().send("light tent for two");
    const last = store.getState().messages.at(-1)!;
    expect(last.text).toBe("Here you go ");
    expect(last.cards).toHaveLength(1);

    await store.getState().addToCart(card);
    expect(store.getState().cart.count).toBe(1);
    expect(store.getState().cart.total_minor).toBe(27800);
  });
});

describe("ProductCard", () => {
  it("renders title and price and calls onAdd", () => {
    const onAdd = vi.fn();
    render(<ProductCard card={card} onAdd={onAdd} />);
    expect(screen.getByText("TrailLite 2P Ultralight Tent")).toBeInTheDocument();
    expect(screen.getByText("¥27,800")).toBeInTheDocument();
    fireEvent.click(screen.getByTestId("vsa-add"));
    expect(onAdd).toHaveBeenCalledWith(card);
  });
});
