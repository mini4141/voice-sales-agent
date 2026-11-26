import { cookies } from "next/headers";
import { redirect } from "next/navigation";

const BFF = process.env.BFF_URL ?? "http://bff:3000";

/** Server-side fetch to the Rails BFF, forwarding the HttpOnly JWT cookie. 401 sends the user to /login. */
export async function bff<T>(path: string): Promise<T> {
  const token = (await cookies()).get("vsa_token")?.value;
  const res = await fetch(BFF + path, { cache: "no-store", headers: token ? { Cookie: `vsa_token=${token}` } : {} });
  if (res.status === 401) redirect("/login");
  if (!res.ok) throw new Error(`${path}: ${res.status}`);
  return res.json() as Promise<T>;
}

export const rangeStart = (range: "24h" | "7d" | "30d") =>
  new Date(Date.now() - { "24h": 864e5, "7d": 7 * 864e5, "30d": 30 * 864e5 }[range]).toISOString();
