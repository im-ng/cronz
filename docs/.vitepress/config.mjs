import { defineConfig } from "vitepress";

// Docs are served from the subdomain root by default. For a legacy GitHub
// Pages project URL (/<repo>/), set DOCS_BASE to that path explicitly.
function normalizeBase(value) {
  const trimmed = String(value || "").trim();
  if (!trimmed || trimmed === "/") return "/";
  return `/${trimmed.replace(/^\/+|\/+$/g, "")}/`;
}
const base = normalizeBase(process.env.DOCS_BASE || "/");

const favicon =
  "data:image/svg+xml," +
  encodeURIComponent(
    '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 64 64">' +
      '<rect width="64" height="64" rx="14" fill="#141210"/>' +
      '<circle cx="32" cy="32" r="18" fill="none" stroke="#e2a13a" stroke-width="4"/>' +
      '<path d="M32 20v13l9 5" fill="none" stroke="#e2a13a" stroke-width="4" stroke-linecap="round"/>' +
      "</svg>",
  );

export default defineConfig({
  title: "cronz.",
  description: "Crontab scheduling for Zig 0.17. Standard library only.",
  base,
  head: [["link", { rel: "icon", href: favicon }]],
  lastUpdated: false,
  markdown: {
    theme: { light: "catppuccin-latte", dark: "catppuccin-mocha" },
  },
  themeConfig: {
    socialLinks: [{ icon: "github", link: "https://github.com/im-ng/cronz" }],
    outline: { level: [2, 3], label: "On this page" },
    search: false,
  },
});
