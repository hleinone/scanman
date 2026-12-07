import { mount } from "svelte";
import "./app.css";
import App from "./App.svelte";
import { api } from "./lib/api";
import { useLanguage } from "./lib/i18n";
import { useAppearance } from "./lib/theme";

// The language and the look chosen in Settings, before anything is shown.
useAppearance(await api.appearance().catch(() => "system" as const));
useLanguage(await api.uiLanguage().catch(() => null));
export default mount(App, { target: document.getElementById("app")! });
