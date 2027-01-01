<script lang="ts">
  import type { Game } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
  import Dialog from "./Dialog.svelte";

  let { game, hasCopy, onremove, onclose }: {
    game: Game;
    hasCopy: boolean; // another folder has the same game, and both use the same mods
    onremove: (dir: string) => Promise<void>;
    onclose: () => void;
  } = $props();

  const own = $derived(
    [...(game.active ?? []), ...(game.inactive ?? [])].filter((m) => m.downloaded && !m.official).map((m) => m.title),
  );
</script>

<Dialog title="Remove {game.name}?" action="Remove" onsubmit={() => onremove(game.dir)} {onclose}>
  <div>
    {#if hasCopy}
      <p>Restomod forgets this copy of the game. The mods stay, because another copy uses them.</p>
    {:else}
      <p>Restomod forgets the game and deletes its mods.</p>
      {#if own.length > 0}
        <p class="own">This includes {own.length === 1 ? "a mod" : "mods"} that you added yourself: {own.join(", ")}</p>
      {/if}
    {/if}
    <p>The game itself stays on your computer.</p>
  </div>
</Dialog>

<style>
  div {
    display: grid;
    gap: 8px;
  }

  .own {
    color: var(--warning);
    overflow-wrap: anywhere;
  }
</style>
