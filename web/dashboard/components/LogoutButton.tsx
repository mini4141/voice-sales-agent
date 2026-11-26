"use client";

import { useRouter } from "next/navigation";
import { call } from "@/lib/client";

export function LogoutButton() {
  const router = useRouter();
  return (
    <button
      onClick={async () => {
        await call("POST", "/api/auth/logout");
        router.push("/login");
        router.refresh();
      }}
    >
      Log out
    </button>
  );
}
