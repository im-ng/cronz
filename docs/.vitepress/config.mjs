import { defineConfig } from "vitepress";

// GitHub Pages serves project sites under /<repo>/. Local builds stay at "/".
const repoBase = process.env.GITHUB_REPOSITORY
  ? `/${process.env.GITHUB_REPOSITORY.split("/")[1]}/`
  : null;
const base = process.env.DOCS_BASE || repoBase || "/";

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
