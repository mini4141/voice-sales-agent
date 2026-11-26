import { atom } from "jotai";

// Dashboard filter state (Jotai).
export type Range = "24h" | "7d" | "30d";
export const rangeAtom = atom<Range>("24h");

// Onboarding wizard state (Jotai): survives step changes without prop drilling.
export interface Wizard {
  step: 1 | 2 | 3;
  source: "crawl" | "shopify";
  shopUrl: string;
  shopifyDomain: string;
  shopifyToken: string;
  personaName: string;
  tone: string;
  language: "en" | "ja";
  origins: string;
}
export const wizardAtom = atom<Wizard>({
  step: 1, source: "crawl", shopUrl: "", shopifyDomain: "demo.myshopify.com", shopifyToken: "shpat_mock_token",
  personaName: "Aki", tone: "friendly", language: "en", origins: "",
});
