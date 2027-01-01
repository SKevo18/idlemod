<script lang="ts">
  import { Browser } from "@wailsio/runtime";
  import Icon from "./Icon.svelte";
  import Modal from "./Modal.svelte";

  let { title, html, onclose, onerror }: {
    title: string;
    html: string; // without scripts, because the backend leaves them out
    onclose: () => void;
    onerror: (error: unknown) => void;
  } = $props();

  let text: HTMLElement | undefined = $state();

  $effect(() => {
    if (!text) return;
    for (const name of ["click", "auxclick", "contextmenu", "dragstart"]) text.addEventListener(name, follow);
    text.focus(); // so that the keys scroll
  });

  // Links open in the browser. Nothing else may happen with them, because a page would replace the app in the window.
  function follow(event: Event) {
    const link = event.target instanceof Element && event.target.closest("a");
    if (!link) return;
    event.preventDefault();
    if (event.type === "click") Browser.OpenURL(link.href).catch(onerror);
  }
</script>

<Modal {title} width={760} {onclose}>
  {#snippet children(close)}
    <div class="readme">
      <header>
        <h2>{title}</h2>
        <button class="icon-button" title="Close" aria-label="Close" onclick={close}><Icon name="close" /></button>
      </header>
      <div class="text" tabindex="-1" bind:this={text}>{@html html}</div>
    </div>
  {/snippet}
</Modal>

<style>
  .readme {
    display: flex;
    flex-direction: column;
    gap: 16px;
    max-height: calc(100vh - 96px);
  }

  header {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
  }

  header h2 {
    font-size: 24px;
    overflow-wrap: anywhere;
  }

  header .icon-button {
    flex: none;
  }

  .text {
    min-height: 0;
    overflow-y: auto;
    margin-right: -24px;
    padding-right: 24px;
    outline: 0;
    line-height: 1.6;
    overflow-wrap: break-word;
    user-select: text;
    -webkit-user-select: text;
  }

  .text :global {
    > * + * {
      margin-top: 12px;
    }

    h1,
    h2,
    h3,
    h4,
    h5,
    h6 {
      font: 600 15px/1.3 system-ui, sans-serif;
    }

    h1,
    h2 {
      font: 400 18px/1.1 "Lilita One", system-ui, sans-serif;
    }

    > * + :is(h1, h2) {
      margin-top: 28px;
    }

    > * + :is(h3, h4, h5, h6) {
      margin-top: 20px;
    }

    ul,
    ol {
      padding-left: 22px;
    }

    li + li,
    li > :is(ul, ol, p + p) {
      margin-top: 4px;
    }

    li:has(> input) {
      list-style: none;
    }

    blockquote {
      color: var(--muted);
    }

    a {
      color: var(--on);
      cursor: pointer;
    }

    code {
      padding: 2px 5px;
      border-radius: 5px;
      font: 0.92em ui-monospace, Consolas, monospace;
      background: var(--raised);
    }

    pre {
      overflow-x: auto;
      padding: 12px 14px;
      border-radius: 8px;
      background: var(--raised);
    }

    pre code {
      padding: 0;
      background: none;
    }

    /* As a block, a wide table scrolls on its own. */
    table {
      display: block;
      width: fit-content;
      max-width: 100%;
      overflow-x: auto;
      border-spacing: 0;
      border-radius: 8px;
      background: var(--raised);
    }

    th,
    td {
      min-width: 90px;
      padding: 7px 14px;
      text-align: left;
      vertical-align: top;
      overflow-wrap: normal;
    }

    table code {
      background: var(--ground);
    }

    th {
      font-weight: 600;
      background: var(--empty);
    }

    hr {
      height: 2px;
      border: 0;
      background: var(--empty);
    }
  }
</style>
