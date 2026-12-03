<script lang="ts">
  import { onMount } from "svelte";
  import { invoke } from "@tauri-apps/api/core";
  import { EditorView, keymap, lineNumbers, highlightActiveLine } from "@codemirror/view";
  import { EditorState } from "@codemirror/state";
  import { defaultKeymap, history, historyKeymap } from "@codemirror/commands";
  import { markdown } from "@codemirror/lang-markdown";
  import { syntaxHighlighting, defaultHighlightStyle } from "@codemirror/language";
  import { linter } from "@codemirror/lint";
  import { spelling } from "./spelling";

  let host: HTMLDivElement;
  let view: EditorView;

  export function text(): string {
    return view.state.doc.toString();
  }

  export function append(more: string) {
    view.dispatch({ changes: { from: view.state.doc.length, insert: more } });
  }

  onMount(() => {
    view = new EditorView({
      parent: host,
      state: EditorState.create({
        doc: "",
        extensions: [
          lineNumbers(),
          highlightActiveLine(),
          history(),
          keymap.of([...defaultKeymap, ...historyKeymap]),
          markdown(),
          syntaxHighlighting(defaultHighlightStyle),
          EditorView.lineWrapping,
          // The webview's own spellchecker stays off: ours comes from Voikko.
          EditorView.contentAttributes.of({ spellcheck: "false", autocorrect: "off", autocapitalize: "off" }),
          linter(spelling((words) => invoke<string[]>("check_words", { words })), { delay: 500 }),
          EditorView.theme({
            "&": { height: "100%", background: "white" },
            ".cm-scroller": { fontFamily: "ui-monospace, Menlo, monospace", fontSize: "13px" },
            ".cm-lintRange-warning": { backgroundImage: "none", textDecoration: "underline wavy #d22", textUnderlineOffset: "3px" },
          }),
        ],
      }),
    });
    invoke<string>("load_document").then((doc) =>
      view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: doc } }),
    );
    return () => view.destroy();
  });
</script>

<div class="editor" bind:this={host}></div>

<style>
  .editor { position: absolute; inset: 0; }
</style>
