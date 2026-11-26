import { createRoot } from "react-dom/client";
import { App } from "./App";
import { createApi } from "./api";
import { createWidgetStore } from "./store";
import css from "./styles.css?inline";

// <script src=".../widget.js" data-key="wk_..." data-api="https://api.example.com"></script>
const script = document.currentScript as HTMLScriptElement | null;
const key = script?.dataset.key || new URLSearchParams(location.search).get("vsa_key");
const apiBase = script?.dataset.api || (script?.src ? new URL(script.src).origin : location.origin);

if (!key) {
  console.warn("[voice-sales-widget] missing data-key");
} else if (!document.getElementById("vsa-widget-root")) {
  const host = document.createElement("div");
  host.id = "vsa-widget-root";
  document.body.appendChild(host);
  const shadow = host.attachShadow({ mode: "open" }); // Shadow DOM keeps host-page CSS out
  const style = document.createElement("style");
  style.textContent = css;
  const mount = document.createElement("div");
  shadow.append(style, mount);
  const api = createApi(apiBase, key);
  createRoot(mount).render(<App store={createWidgetStore(api)} api={api} />);
}
