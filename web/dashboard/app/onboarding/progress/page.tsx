import { CrawlProgress } from "@/components/CrawlProgress";
import { Shell } from "@/components/Shell";
import { bff } from "@/lib/api";
import type { Merchant } from "@/lib/types";

export const dynamic = "force-dynamic";

export default async function Progress() {
  const merchant = await bff<Merchant>("/api/merchant");
  return (
    <Shell title="Learning your catalogue">
      <CrawlProgress initial={merchant} />
    </Shell>
  );
}
