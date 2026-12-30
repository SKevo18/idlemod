<script lang="ts">
  import { App as Backend, type State } from "../bindings/github.com/SKevo18/idlemod/app";
  import type { Wine } from "../bindings/github.com/SKevo18/idlemod/internal/launch";
  import Icon from "./Icon.svelte";

  let { wine, onsaved, onclose }: {
    wine: Wine;
    onsaved: (state: State) => void;
    onclose: () => void;
  } = $props();

  // svelte-ignore state_referenced_locally
  let program = $state(wine.program);
  // svelte-ignore state_referenced_locally
  let prefix = $state(wine.prefix);
  let error = $state("");
  let dialog: HTMLDialogElement;

  $effect(() => dialog.showModal());

  async function attempt(action: () => Promise<void>) {
    error = "";
    try {
      await action();
    } catch (e) {
      const text = e instanceof Error ? e.message : String(e);
      error = text.charAt(0).toUpperCase() + text.slice(1);
    }
  }

  const chooseProgram = () => attempt(async () => {
    program = (await Backend.ChooseWine()) || program;
  });

  const choosePrefix = () => attempt(async () => {
    prefix = (await Backend.ChoosePrefix()) || prefix;
  });

  const save = (event: SubmitEvent) => {
    event.preventDefault();
    void attempt(async () => {
      onsaved(await Backend.SetWine(program.trim(), prefix.trim()));
      dialog.close();
    });
  };
</script>

<dialog bind:this={dialog} {onclose} aria-labelledby="settings-title">
  <form onsubmit={save}>
    <h2 id="settings-title">Settings</h2>
    <div class="field">
      <label for="program">Wine program</label>
      <span class="hint" title="Idlemod finds CrossOver bottles and Wine prefixes by itself. With a program here, all games start with it instead.">
        <Icon name="info" size={16} />
      </span>
      <input id="program" bind:value={program} placeholder="Found automatically" spellcheck="false" autocomplete="off" />
      <button type="button" class="secondary" onclick={chooseProgram}>Choose</button>
    </div>
    <div class="field">
      <label for="prefix">Wine prefix</label>
      <span class="hint" title="The folder with the Windows files of Wine. A game that is inside another prefix uses that one.">
        <Icon name="info" size={16} />
      </span>
      <input id="prefix" bind:value={prefix} placeholder="~/.wine" disabled={!program.trim()} spellcheck="false" autocomplete="off" />
      <button type="button" class="secondary" disabled={!program.trim()} onclick={choosePrefix}>Choose</button>
    </div>
    {#if error}<p class="error" role="alert"><Icon name="warning" />{error}</p>{/if}
    <div class="actions">
      <button type="button" class="secondary" onclick={() => dialog.close()}>Cancel</button>
      <button class="button">Save</button>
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

  .field {
    display: grid;
    grid-template-columns: auto auto 1fr auto;
    align-items: center;
    gap: 6px;
  }

  label {
    font-weight: 600;
  }

  .hint {
    display: grid;
    color: var(--muted);
  }

  input {
    grid-column: 1 / 4;
    min-width: 0;
    height: 36px;
    padding: 0 12px;
    border: 0;
    border-radius: 8px;
    font: inherit;
    color: inherit;
    background: var(--raised);
    user-select: text;
    -webkit-user-select: text;
  }

  input:focus-visible {
    outline: 2px solid var(--on);
  }

  input::placeholder {
    color: var(--muted);
  }

  .secondary {
    height: 36px;
    padding: 0 16px;
    border-radius: 8px;
    background: var(--raised);
  }

  .secondary:hover:not(:disabled) {
    background: color-mix(in srgb, var(--ink) 12%, var(--raised));
  }

  :disabled {
    opacity: 0.5;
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
