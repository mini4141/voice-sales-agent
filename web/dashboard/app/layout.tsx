import type { Metadata } from "next";
import "./globals.css";

export const metadata: Metadata = { title: "Voice Sales Agent", description: "Merchant dashboard" };

export default function RootLayout({ children }: { children: React.ReactNode }) {
  return (
    <html lang="en">
      <body>{children}</body>
    </html>
  );
}
