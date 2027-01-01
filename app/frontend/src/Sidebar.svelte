<script lang="ts">
  import type { Game } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
  import Icon from "./Icon.svelte";

  let { games, selected, scanning, onselect, onmenu, onadd, onscan, onsettings }: {
    games: Game[];
    selected?: string;
    scanning: boolean;
    onselect: (dir: string) => void;
    onmenu: (dir: string, x: number, y: number) => void;
    onadd: () => void;
    onscan: () => void;
    onsettings?: () => void;
  } = $props();

  const isTwice = (game: Game) => games.filter((g) => g.id === game.id).length > 1;

  function openMenu(event: MouseEvent, game: Game) {
    event.preventDefault();
    onmenu(game.dir, event.clientX, event.clientY);
  }
</script>

<nav>
  <ul>
    {#each games as game (game.dir)}
      <li>
        <button
          class="game"
          aria-current={game.dir === selected}
          title={game.dir}
          onclick={() => onselect(game.dir)}
          oncontextmenu={(event) => openMenu(event, game)}
        >
          {#if game.icon}
            <img src={game.icon} alt="" />
          {:else}
            <span class="no-icon"></span>
          {/if}
          <span class="text">
            <span class="name">{game.name}</span>
            {#if isTwice(game)}<span class="place">{game.place}</span>{/if}
          </span>
          {#if game.running}<span class="running" title="Running"></span>{/if}
        </button>
      </li>
    {/each}
  </ul>
  <div class="actions">
    <button class="action" onclick={onadd}><Icon name="folderPlus" />Add folder</button>
    <button class="action" disabled={scanning} title="Look for new games and mods" aria-label="Look for new games and mods" onclick={onscan}>
      <Icon name="refresh" spin={scanning} />
    </button>
    {#if onsettings}
      <button class="action" title="Settings" aria-label="Settings" onclick={onsettings}><Icon name="settings" /></button>
    {/if}
  </div>
</nav>

<style>
  nav {
    display: flex;
    flex-direction: column;
    min-height: 0;
    padding-top: var(--top);
    color: var(--side-ink);
    background: var(--side);
    --wails-draggable: drag;
  }

  ul {
    flex: 1;
    overflow-y: auto;
    list-style: none;
    padding: 4px 12px;
  }

  button {
    border-radius: 8px;
    --wails-draggable: no-drag;
  }

  .game {
    display: flex;
    align-items: center;
    gap: 12px;
    width: 100%;
    min-height: 48px;
    padding: 6px 10px;
    text-align: left;
  }

  button:hover:not(:disabled) {
    background: color-mix(in srgb, var(--side-raised) 50%, transparent);
  }

  .game[aria-current="true"] {
    background: var(--side-raised);
  }

  img,
  .no-icon {
    flex: none;
    width: 32px;
    height: 32px;
  }

  .no-icon {
    border-radius: 6px;
    background: var(--side-raised);
  }

  .text {
    flex: 1;
    min-width: 0;
  }

  .name,
  .place {
    display: block;
    line-height: 1.25;
  }

  .place {
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
    font-size: 12px;
    color: var(--side-muted);
  }

  .running {
    width: 10px;
    height: 10px;
    border-radius: 50%;
    background: #7fd67f;
  }

  .actions {
    display: flex;
    padding: 12px;
  }

  .action {
    display: flex;
    align-items: center;
    gap: 8px;
    height: 36px;
    padding: 0 10px;
    color: var(--side-muted);
  }

  .action:first-child {
    margin-right: auto;
  }

  .action:hover:not(:disabled) {
    color: var(--side-ink);
  }
</style>
