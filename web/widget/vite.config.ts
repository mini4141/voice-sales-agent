/// <reference types="vitest/config" />
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// Library mode: one self-contained IIFE (widget.js) with CSS inlined for the Shadow DOM.
export default defineConfig(({ mode }) => ({
  plugins: [react()],
  define: mode === "test" ? {} : { "process.env.NODE_ENV": JSON.stringify("production") },
  build: {
    lib: { entry: "src/main.tsx", name: "VoiceSalesWidget", formats: ["iife"], fileName: () => "widget.js" },
    cssCodeSplit: false,
    minify: true,
  },
  test: { environment: "jsdom", setupFiles: ["src/test/setup.ts"], globals: true },
}));
