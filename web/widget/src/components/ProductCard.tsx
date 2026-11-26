import type { Card } from "../api";

export const formatPrice = (minor: number, currency: string) =>
  (currency === "JPY" ? "¥" : currency + " ") + minor.toLocaleString("en-US");

export function ProductCard({ card, onAdd }: { card: Card; onAdd: (card: Card) => void }) {
  return (
    <div className="card" data-testid="vsa-card">
      {card.image_url && <img src={card.image_url} alt="" />}
      <div className="card-body">
        <a href={card.url} target="_blank" rel="noreferrer" className="card-title">
          {card.title}
        </a>
        <div className="price">{formatPrice(card.price_minor, card.currency)}</div>
        <button data-testid="vsa-add" onClick={() => onAdd(card)}>
          Add to cart
        </button>
      </div>
    </div>
  );
}
