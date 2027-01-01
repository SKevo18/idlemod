<script lang="ts">
  import type { Snippet } from "svelte";

  let { title, width = 520, onclose, children }: {
    title: string;
    width?: number;
    onclose: () => void;
    children: Snippet<[close: () => void]>;
  } = $props();

  let dialog: HTMLDialogElement;

  $effect(() => dialog.showModal());
</script>

<dialog bind:this={dialog} {onclose} aria-label={title} style:--width="{width}px">
  {@render children(() => dialog.close())}
</dialog>

<style>
  dialog {
    width: min(var(--width), calc(100vw - 48px));
    margin: auto;
    padding: 24px;
    border: 0;
    border-radius: 14px;
    color: var(--ink);
    background: var(--ground);
    box-shadow: 0 12px 48px rgb(0 0 0 / 0.4);
  }

  dialog::backdrop {
    background: rgb(0 0 0 / 0.4);
  }
</style>
