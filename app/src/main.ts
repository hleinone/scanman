import { mount } from "svelte";
import "./app.css";
import App from "./App.svelte";
import { api } from "./lib/api";
import { useLanguage } from "./lib/i18n";

// The language chosen in Settings, before anything is shown.
useLanguage(await api.uiLanguage().catch(() => null));
export default mount(App, { target: document.getElementById("app")! });
