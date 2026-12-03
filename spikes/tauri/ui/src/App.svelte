<script lang="ts">
  import { onMount } from "svelte";
  import { invoke } from "@tauri-apps/api/core";
  import { listen } from "@tauri-apps/api/event";
  import ScanView from "./ScanView.svelte";
  import Editor from "./Editor.svelte";

  type UiStrings = { lang: string; save_button: string };

  let strings = $state<UiStrings>({ lang: "en", save_button: "" });
  let status = $state("");
  let editor: Editor;

  onMount(() => {
    invoke<UiStrings>("strings").then((s) => (strings = s));
    invoke<boolean>("self_test").then(async (on) => {
      if (!on) return;
      await new Promise((r) => setTimeout(r, 1000));
      editor.append("\nTämä rivi sisältää kirjotusvirheen ja toisenkin virheeen.\n");
      await new Promise((r) => setTimeout(r, 1500));
      await save();
      await toggleLanguage();
    });
    const off = listen<UiStrings>("language-changed", (e) => (strings = e.payload));
    return () => { off.then((f) => f()); };
  });

  async function save() {
    try {
      status = await invoke<string>("save_text", { text: editor.text() });
    } catch (e) {
      status = String(e);
    }
  }

  async function toggleLanguage() {
    strings = await invoke<UiStrings>("set_language", { lang: strings.lang === "fi" ? "en" : "fi" });
  }
</script>

<div class="app">
  <header>
    <button onclick={save}>{strings.save_button}</button>
    <button class="lang" onclick={toggleLanguage} title="Language">
      <span class:on={strings.lang === "en"}>EN</span> / <span class:on={strings.lang === "fi"}>FI</span>
    </button>
    <span class="status">{status}</span>
  </header>
  <main>
    <section class="left"><ScanView src="spike://page/scan.png" /></section>
    <section class="right"><Editor bind:this={editor} /></section>
  </main>
</div>

<style>
  .app { display: flex; flex-direction: column; height: 100%; }
  header { display: flex; gap: 8px; align-items: center; padding: 6px 10px; border-bottom: 1px solid #ccc; background: #fafafa; }
  .lang span { opacity: 0.45; }
  .lang span.on { opacity: 1; font-weight: 600; }
  .status { color: #666; overflow: hidden; text-overflow: ellipsis; white-space: nowrap; }
  main { flex: 1; display: flex; min-height: 0; }
  section { flex: 1; min-width: 0; position: relative; }
  .left { border-right: 1px solid #ccc; }
</style>
