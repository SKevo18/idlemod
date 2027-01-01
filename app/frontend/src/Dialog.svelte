<script lang="ts">
  import type { Snippet } from "svelte";
  import Icon from "./Icon.svelte";
  import Modal from "./Modal.svelte";
  import { messageOf } from "./errors";

  let { title, action, onsubmit, onclose, children: fields }: {
    title: string;
    action: string; // the label of the button that submits
    onsubmit: () => Promise<void>; // the dialog closes after it, or shows its error
    onclose: () => void;
    children: Snippet<[attempt: (action: () => Promise<void>) => Promise<void>]>; // attempt shows an error in the dialog
  } = $props();

  let error = $state("");
  let busy = $state(false);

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

  function submit(event: SubmitEvent, close: () => void) {
    event.preventDefault();
    void attempt(async () => {
      await onsubmit();
      close();
    });
  }
</script>

<Modal {title} {onclose}>
  {#snippet children(close)}
    <form onsubmit={(event) => submit(event, close)}>
      <h2>{title}</h2>
      {@render fields(attempt)}
      {#if error}<p class="error" role="alert"><Icon name="warning" />{error}</p>{/if}
      <div class="actions">
        <button type="button" class="button secondary" onclick={close}>Cancel</button>
        <button class="button" disabled={busy}>{action}</button>
      </div>
    </form>
  {/snippet}
</Modal>

<style>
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
