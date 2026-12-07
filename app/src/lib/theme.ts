// The application's look (Settings > Appearance): light, dark, or as the system is, which
// follows the system as it changes. The colours are app.css's variables, chosen by
// html[data-theme].

export type Appearance = "system" | "light" | "dark";

const query = typeof matchMedia === "function" ? matchMedia("(prefers-color-scheme: dark)") : null;
let chosen: Appearance = "system";

function apply() {
  const dark = chosen === "dark" || (chosen === "system" && !!query?.matches);
  document.documentElement.dataset.theme = dark ? "dark" : "light";
}
query?.addEventListener("change", apply);

/** Uses `appearance` from now on. */
export function useAppearance(appearance: Appearance) {
  chosen = appearance;
  apply();
}
