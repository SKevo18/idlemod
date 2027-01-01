<script lang="ts">
  import type { Mod } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
  import Icon from "./Icon.svelte";
  import ModIcon from "./ModIcon.svelte";
  import ModSettings from "./ModSettings.svelte";
  import Switch from "./Switch.svelte";
  import { isChanged, type Values } from "./values";

  let {
    mod, gameID, active = false, dragged = false, notes = [], open = false, reading, changing, locked, ontoggle,
    onreadme, ondownload, onremove, ondrag, onmove, onopen, onvalues,
  }: {
    mod: Mod;
    gameID: string;
    active?: boolean;
    dragged?: boolean;
    notes?: string[];
    open?: boolean; // the settings show
    reading: boolean; // the README loads
    changing: boolean; // a download or removal runs
    locked: boolean; // the game uses its mods
    ontoggle: () => void;
    onreadme: () => void;
    ondownload: () => void;
    onremove?: () => void;
    ondrag?: (event: PointerEvent) => void;
    onmove?: (by: number) => void;
    onopen?: () => void; // opens or closes the settings
    onvalues?: (values: Values) => void;
  } = $props();

  const hasSettings = $derived(active && (mod.settings ?? []).length > 0);
  // Most mods are only a few kilobytes, which nobody needs to know.
  const size = $derived(mod.size >= 1e6 ? `${Math.round(mod.size / 1e6)} MB` : "");

  function key(event: KeyboardEvent) {
    const by = { ArrowUp: -1, ArrowDown: 1 }[event.key];
    if (by) {
      event.preventDefault();
      onmove?.(by);
    }
  }
</script>

<div class={["row", { dragged }]}>
  <div class="head">
    {#if ondrag}
      <button class="grip" title="Drag to change the order" aria-label="Move {mod.title} with the arrow keys" onpointerdown={ondrag} onkeydown={key}>
        <Icon name="grip" />
      </button>
    {/if}
    <ModIcon {gameID} {mod} />
    <div class="text">
      <p class="title">
        {mod.title}
        {#if mod.author}<span class="author">by {mod.author}</span>{/if}
        {#if mod.script}
          <span class="script" title="A script that runs inside the game"><Icon name="script" size={16} /></span>
        {/if}
      </p>
      {#if mod.description}<p class="description">{mod.description}</p>{/if}
      {#if mod.problem}<p class="note">{mod.problem}</p>{/if}
      {#each notes as note}<p class="note">{note}</p>{/each}
    </div>
    <div class="tools">
      {#if size && (!mod.downloaded || mod.outdated)}<span class="size">{size}</span>{/if}
      {#if reading}
        <span class="icon-button" role="status" aria-label="Loading the readme of {mod.title}">
          <Icon name="loader" spin />
        </span>
      {:else if mod.readme}
        <button class="icon-button" title="Readme" aria-label="Readme of {mod.title}" onclick={onreadme}>
          <Icon name="book" />
        </button>
      {/if}
      {#if changing}
        <span class="icon-button" role="status" aria-label="Working on {mod.title}"><Icon name="loader" spin /></span>
      {:else if !mod.downloaded}
        <button class="icon-button" title="Download" aria-label="Download {mod.title}" onclick={ondownload}>
          <Icon name="download" />
        </button>
      {:else}
        {#if mod.outdated}
          <button
            class="icon-button"
            disabled={locked}
            title="Update"
            aria-label="Update {mod.title}"
            onclick={ondownload}
          >
            <Icon name="download" />
          </button>
        {/if}
        {#if mod.official && onremove}
          <button
            class="icon-button"
            disabled={locked}
            title="Remove the download"
            aria-label="Remove {mod.title}"
            onclick={onremove}
          >
            <Icon name="remove" />
          </button>
        {/if}
      {/if}
      {#if hasSettings}
        <button
          class={["icon-button", "settings", { changed: isChanged(mod) }]}
          title="Settings"
          aria-label="Settings of {mod.title}{isChanged(mod) ? ', changed' : ''}"
          aria-expanded={open}
          onclick={onopen}
        >
          <Icon name="sliders" />
        </button>
      {/if}
      {#if mod.downloaded}
        <Switch
          on={active}
          label={mod.title}
          disabled={changing || (!active && mod.problem !== "")}
          {ontoggle}
        />
      {/if}
    </div>
  </div>
  {#if hasSettings && open && onvalues}
    <ModSettings {mod} {gameID} locked={locked || changing} {onvalues} />
  {/if}
</div>

<style>
  .row {
    border-radius: 10px;
    background: var(--raised);
  }

  .head {
    display: flex;
    flex-wrap: wrap;
    align-items: center;
    gap: 4px 12px;
    min-height: 68px;
    padding: 10px 16px 10px 10px;
  }

  .dragged {
    box-shadow: 0 4px 16px rgb(0 0 0 / 0.25);
  }

  .grip {
    align-self: stretch;
    margin: -10px -8px -10px -10px;
    padding: 0 4px 0 6px;
    border-radius: 10px;
    color: var(--muted);
    cursor: grab;
    outline-offset: -2px;
    touch-action: none;
  }

  .dragged .grip {
    cursor: grabbing;
  }

  /* In a narrow window, the buttons move below a text that would get less room than this. */
  .text {
    flex: 1 1 150px;
    min-width: 0;
    overflow-wrap: break-word;
  }

  .tools {
    display: flex;
    align-items: center;
    gap: 4px;
    margin-left: auto;
  }

  .tools > :global([role="switch"]) {
    margin-left: 8px;
  }

  .title {
    display: flex;
    align-items: center;
    gap: 8px;
    font-weight: 600;
  }

  .author {
    font-weight: 400;
    color: var(--muted);
  }

  .script {
    display: grid;
    color: var(--muted);
  }

  .description {
    color: var(--muted);
  }

  .size {
    margin-right: 4px;
    color: var(--muted);
  }

  .icon-button {
    flex: none;
  }

  span.icon-button {
    pointer-events: none;
  }

  .icon-button:disabled {
    opacity: 0.4;
  }

  .icon-button:hover:not(:disabled) {
    background: var(--ground);
  }

  .settings {
    position: relative;
  }

  .settings[aria-expanded="true"] {
    color: var(--ink);
    background: var(--ground);
  }

  .changed::after {
    content: "";
    position: absolute;
    inset: 3px 3px auto auto;
    width: 8px;
    height: 8px;
    border-radius: 50%;
    background: var(--on);
  }

  .note {
    color: var(--warning);
  }
</style>
