<script lang="ts">
  import type { Mod } from "../bindings/github.com/SKevo18/idlemod/internal/library";
  import Icon from "./Icon.svelte";

  let { mod, active = false, dragged = false, notes = [], ontoggle, ondrag, onmove }: {
    mod: Mod;
    active?: boolean;
    dragged?: boolean;
    notes?: string[];
    ontoggle: () => void;
    ondrag?: (event: PointerEvent) => void;
    onmove?: (by: number) => void;
  } = $props();

  function key(event: KeyboardEvent) {
    const by = { ArrowUp: -1, ArrowDown: 1 }[event.key];
    if (by) {
      event.preventDefault();
      onmove?.(by);
    }
  }
</script>

<div class={["row", { dragged }]}>
  {#if active}
    <button class="grip" title="Drag to change the order" aria-label="Move {mod.title} with the arrow keys" onpointerdown={ondrag} onkeydown={key}>
      <Icon name="grip" />
    </button>
  {/if}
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
  <button
    class="switch"
    role="switch"
    aria-checked={active}
    aria-label={mod.title}
    disabled={!mod.usable && !active}
    onclick={ontoggle}
  ></button>
</div>

<style>
  .row {
    display: flex;
    align-items: center;
    gap: 12px;
    min-height: 60px;
    padding: 10px 16px;
    border-radius: 10px;
    background: var(--raised);
  }

  .dragged {
    box-shadow: 0 4px 16px rgb(0 0 0 / 0.25);
  }

  .grip {
    align-self: stretch;
    margin: -10px -4px -10px -16px;
    padding: 0 4px 0 12px;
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
