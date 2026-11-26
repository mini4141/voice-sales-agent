import { Shell } from "@/components/Shell";
import { bff } from "@/lib/api";
import { type Product, yen } from "@/lib/types";

export const dynamic = "force-dynamic";

export default async function Products() {
  const data = await bff<{ products: Product[]; total: number; indexed: number }>("/api/merchant/products?limit=100");
  return (
    <Shell title="Products">
      <div className="panel">
        <p data-testid="product-count">{data.total} products, {data.indexed} indexed for search</p>
        <table>
          <thead><tr><th>Title</th><th>Category</th><th>Price</th><th>Stock</th></tr></thead>
          <tbody>
            {data.products.map((p) => (
              <tr key={p.id}><td>{p.title}</td><td>{p.category}</td><td>{yen(p.price_minor, p.currency)}</td><td>{p.in_stock ? "in stock" : "out of stock"}</td></tr>
            ))}
          </tbody>
        </table>
      </div>
    </Shell>
  );
}
