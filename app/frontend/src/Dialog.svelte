<script lang="ts">
  import type { Snippet } from "svelte";
  import Icon from "./Icon.svelte";
  import { messageOf } from "./errors";

  let { title, action, onsubmit, onclose, children }: {
    title: string;
    action: string; // the label of the button that submits
    onsubmit: () => Promise<void>; // the dialog closes after it, or shows its error
    onclose: () => void;
    children: Snippet<[attempt: (action: () => Promise<void>) => Promise<void>]>; // attempt shows an error in the dialog
  } = $props();

  let dialog: HTMLDialogElement;
  let error = $state("");
  let busy = $state(false);

  $effect(() => dialog.showModal());

  async function attempt(action: () => Promise<void>) {
    busy = true;
    error = "";
    try {
      await action();
    } catch (e) {
      error = messageOf(e);
    } finally {
      busy = false;
    }
  }

  function submit(event: SubmitEvent) {
    event.preventDefault();
    void attempt(async () => {
      await onsubmit();
      dialog.close();
    });
  }
</script>

<dialog bind:this={dialog} {onclose} aria-labelledby="dialog-title">
  <form onsubmit={submit}>
    <h2 id="dialog-title">{title}</h2>
    {@render children(attempt)}
    {#if error}<p class="error" role="alert"><Icon name="warning" />{error}</p>{/if}
    <div class="actions">
      <button type="button" class="button secondary" onclick={() => dialog.close()}>Cancel</button>
      <button class="button" disabled={busy}>{action}</button>
    </div>
  </form>
</dialog>

<style>
  dialog {
    width: min(520px, calc(100vw - 48px));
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

  form {
    display: grid;
    gap: 20px;
  }

  .error {
    display: flex;
    gap: 8px;
    color: var(--warning);
    overflow-wrap: anywhere;
  }

  .actions {
    display: flex;
    justify-content: flex-end;
    gap: 8px;
  }
</style>
