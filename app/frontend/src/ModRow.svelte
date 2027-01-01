<script lang="ts">
  import type { Mod } from "../bindings/github.com/SKevo18/restomod/internal/library";
  import Icon from "./Icon.svelte";
  import ModIcon from "./ModIcon.svelte";

  let {
    mod, gameID, active = false, dragged = false, notes = [], changing, locked, ontoggle, ondownload, onremove, ondrag, onmove,
  }: {
    mod: Mod;
    gameID: string;
    active?: boolean;
    dragged?: boolean;
    notes?: string[];
    changing: boolean; // a download or removal runs
    locked: boolean; // the game uses its mods
    ontoggle: () => void;
    ondownload: () => void;
    onremove?: () => void;
    ondrag?: (event: PointerEvent) => void;
    onmove?: (by: number) => void;
  } = $props();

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
    {#if !mod.usable}<p class="note">Scripts do not work with this version of the game.</p>{/if}
    {#each notes as note}<p class="note">{note}</p>{/each}
  </div>
  {#if size && (!mod.downloaded || mod.outdated)}<span class="size">{size}</span>{/if}
  {#if changing}
    <span class="icon-button" role="status" aria-label="Working on {mod.title}"><Icon name="loader" spin /></span>
  {:else if !mod.downloaded}
    <button class="icon-button" title="Download" aria-label="Download {mod.title}" onclick={ondownload}>
      <Icon name="download" />
    </button>
  {:else}
    {#if mod.outdated}
      <button class="icon-button" disabled={locked} title="Update" aria-label="Update {mod.title}" onclick={ondownload}>
        <Icon name="download" />
      </button>
    {/if}
    {#if mod.official && onremove}
      <button class="icon-button" disabled={locked} title="Remove the download" aria-label="Remove {mod.title}" onclick={onremove}>
        <Icon name="remove" />
      </button>
    {/if}
  {/if}
  {#if mod.downloaded}
    <button
      class="switch"
      role="switch"
      aria-checked={active}
      aria-label={mod.title}
      disabled={changing || (!mod.usable && !active)}
      onclick={ontoggle}
    ></button>
  {/if}
</div>

<style>
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 68px;
    padding: 10px 16px 10px 10px;
    border-radius: 10px;
    background: var(--raised);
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

  .text {
    flex: 1;
    min-width: 0;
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
    flex: none;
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

  .note {
    color: var(--warning);
    overflow-wrap: anywhere;
  }

  .switch {
    position: relative;
    flex: none;
    width: 40px;
    height: 24px;
    border-radius: 12px;
    background: var(--off);
    transition: background 0.15s;
  }

  .switch::after {
    content: "";
    position: absolute;
    inset: 3px auto auto 3px;
    width: 18px;
    height: 18px;
    border-radius: 50%;
    background: #fff;
    transition: translate 0.15s;
  }

  .switch[aria-checked="true"] {
    background: var(--on);
  }

  .switch[aria-checked="true"]::after {
    translate: 16px;
  }

  .switch:disabled {
    opacity: 0.4;
  }
</style>
