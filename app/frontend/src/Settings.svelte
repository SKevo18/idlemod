<script lang="ts">
  import { App as Backend } from "../bindings/github.com/SKevo18/restomod/app";
  import type { Wine } from "../bindings/github.com/SKevo18/restomod/internal/launch";
  import Dialog from "./Dialog.svelte";
  import Icon from "./Icon.svelte";

  let { wine, onsave, onclose }: {
    wine: Wine;
    onsave: (program: string, prefix: string) => Promise<void>;
    onclose: () => void;
  } = $props();

  // svelte-ignore state_referenced_locally
  let program = $state(wine.program);
  // svelte-ignore state_referenced_locally
  let prefix = $state(wine.prefix);

  // The dialogs of the system give an empty path if the user cancels.
  async function chooseProgram() {
    program = (await Backend.ChooseWine()) || program;
  }
  async function choosePrefix() {
    prefix = (await Backend.ChoosePrefix()) || prefix;
  }
</script>

<Dialog title="Settings" action="Save" onsubmit={() => onsave(program.trim(), prefix.trim())} {onclose}>
  {#snippet children(attempt)}
    <div class="field">
      <label for="program">Wine program</label>
      <span class="hint" title="Restomod finds CrossOver bottles and Wine prefixes by itself. With a program here, all games start with it instead.">
        <Icon name="info" size={16} />
      </span>
      <input id="program" bind:value={program} placeholder="Found automatically" spellcheck="false" autocomplete="off" />
      <button type="button" class="button secondary" onclick={() => attempt(chooseProgram)}>Choose</button>
    </div>
    <div class="field">
      <label for="prefix">Wine prefix</label>
      <span class="hint" title="The folder with the Windows files of Wine. A game that is inside another prefix uses that one.">
        <Icon name="info" size={16} />
      </span>
      <input id="prefix" bind:value={prefix} placeholder="~/.wine" disabled={!program.trim()} spellcheck="false" autocomplete="off" />
      <button type="button" class="button secondary" disabled={!program.trim()} onclick={() => attempt(choosePrefix)}>Choose</button>
    </div>
  {/snippet}
</Dialog>

<style>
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

  input:disabled {
    opacity: 0.5;
  }
</style>
