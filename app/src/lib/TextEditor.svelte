<script lang="ts">
  // The page's text. Each change goes to the application, which saves it shortly after
  // typing stops. Text from outside (a new reading) replaces the document only when it
  // differs from what was typed, and starts a fresh undo history when the page changes.
  import { onMount } from "svelte";
  import { EditorView, keymap, highlightActiveLine, placeholder } from "@codemirror/view";
  import { EditorState } from "@codemirror/state";
  import { defaultKeymap, history, historyKeymap } from "@codemirror/commands";

  let { pageKey, text, empty, onchange }: { pageKey: string; text: string; empty: string; onchange: (text: string) => void } = $props();

  let host: HTMLDivElement;
  let view: EditorView | undefined;
  let shownKey = "";
  /** Set while the document is replaced from outside, so that isn't sent back. */
  let replacing = false;

  function state(doc: string): EditorState {
    return EditorState.create({
      doc,
      extensions: [
        highlightActiveLine(),
        history(),
        keymap.of([...defaultKeymap, ...historyKeymap]),
        EditorView.lineWrapping,
        placeholder(empty),
        // The webview's own spellchecker stays off; spelling comes later from our helper.
        EditorView.contentAttributes.of({ spellcheck: "false", autocorrect: "off", autocapitalize: "off" }),
        EditorView.updateListener.of((u) => { if (u.docChanged && !replacing) onchange(u.state.doc.toString()); }),
        EditorView.theme({
          "&": { height: "100%", background: "white" },
          "&.cm-focused": { outline: "none" },
          // Monospace, so spacing and columns in the text show as they are.
          ".cm-scroller": {
            fontFamily: 'ui-monospace, "SF Mono", Menlo, Consolas, "DejaVu Sans Mono", monospace',
            fontSize: "13.5px",
            lineHeight: "1.6",
            cursor: "text",
          },
          ".cm-content": { padding: "14px 18px", userSelect: "text", cursor: "text" },
          ".cm-activeLine": { backgroundColor: "rgba(31, 111, 214, 0.06)" },
          ".cm-placeholder": { color: "#8e8e93" },
        }),
      ],
    });
  }

  $effect(() => {
    const key = pageKey, incoming = text;
    if (!view) return;
    if (key !== shownKey) {
      shownKey = key;
      view.setState(state(incoming));
    } else if (incoming !== view.state.doc.toString() && !view.hasFocus) {
      replacing = true;
      view.dispatch({ changes: { from: 0, to: view.state.doc.length, insert: incoming } });
      replacing = false;
    }
  });

  onMount(() => {
    shownKey = pageKey;
    view = new EditorView({ parent: host, state: state(text) });
    return () => view?.destroy();
  });
</script>

<div class="editor" bind:this={host}></div>

<style>
  .editor { position: absolute; inset: 0; }
</style>
