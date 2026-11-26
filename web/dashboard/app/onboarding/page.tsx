import { Shell } from "@/components/Shell";
import { Wizard } from "@/components/Wizard";
import { bff } from "@/lib/api";
import type { Merchant } from "@/lib/types";

export const dynamic = "force-dynamic";

export default async function Onboarding() {
  await bff<Merchant>("/api/merchant"); // auth gate
  return (
    <Shell title="Set up your shop">
      <Wizard />
    </Shell>
  );
}
