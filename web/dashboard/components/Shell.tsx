import Link from "next/link";
import { LogoutButton } from "./LogoutButton";

export function Shell({ title, children }: { title: string; children: React.ReactNode }) {
  return (
    <>
      <nav className="top">
        <span className="brand">Voice Sales Agent</span>
        <Link href="/dashboard">Analytics</Link>
        <Link href="/products">Products</Link>
        <Link href="/onboarding">Onboarding</Link>
        <LogoutButton />
      </nav>
      <main>
        <h1>{title}</h1>
        {children}
      </main>
    </>
  );
}
