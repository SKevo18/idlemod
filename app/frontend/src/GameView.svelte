<script lang="ts">
  import { flip } from "svelte/animate";
  import { App as Backend } from "../bindings/github.com/SKevo18/idlemod/app";
  import type { Game, Mod } from "../bindings/github.com/SKevo18/idlemod/internal/library";
  import type { Conflict } from "../bindings/github.com/SKevo18/idlemod/internal/mod";
  import Icon from "./Icon.svelte";
  import ModRow from "./ModRow.svelte";

  let { game, busy, refreshing, refreshError, changing, onplay, onrefresh, ondownload, onremove, onerror }: {
    game: Game;
    busy: string;
    refreshing: boolean;
    refreshError: string;
    changing: ReadonlySet<string>;
    onplay: () => void;
    onrefresh: () => void;
    ondownload: (id: string) => void;
    onremove: (id: string) => void;
    onerror: (error: unknown) => void;
  } = $props();

  let active: Mod[] = $derived(game.active ?? []);
  let inactive: Mod[] = $derived(game.inactive ?? []);
  let conflicts: Conflict[] = $state([]);
  let problem = $state("");
  let list: HTMLUListElement | undefined = $state();
  let dragged = $state("");

  const problems = $derived([...(problem ? [problem] : []), ...(game.running ? [] : (game.problems ?? []))]);

  let checks = 0;
  let saving: Promise<void> = Promise.resolve();

  $effect(() => {
    void check(active.map((m) => m.id));
  });

  // check asks which mods get in each other's way. An answer for an older order is ignored.
  async function check(ids: string[]) {
    const number = ++checks;
    let found: Conflict[] = [];
    let failure = "";
    try {
      found = (await Backend.Check(game.dir, ids)) ?? [];
    } catch (e) {
      failure = e instanceof Error ? e.message : String(e);
    }
    if (number === checks) {
      conflicts = found;
      problem = failure;
    }
  }

  function save() {
    saving = Backend.SetMods(game.dir, active.map((m) => m.id)).catch(onerror);
  }

  // The state that comes back must have the last change.
  async function afterSaving(action: () => void) {
    await saving;
    action();
  }

  const isChanging = (mod: Mod) => changing.has(`${game.id}/${mod.id}`);

  function toggle(mod: Mod) {
    if (active.some((m) => m.id === mod.id)) {
      active = active.filter((m) => m.id !== mod.id);
      inactive = [...inactive, mod].sort((a, b) => a.title.localeCompare(b.title));
    } else {
      inactive = inactive.filter((m) => m.id !== mod.id);
      active = [...active, mod];
    }
    save();
  }

  function move(id: string, to: number) {
    const from = active.findIndex((m) => m.id === id);
    if (from < 0 || to < 0 || to >= active.length || to === from) return;
    const mods = [...active];
    mods.splice(to, 0, ...mods.splice(from, 1));
    active = mods;
  }

  function drag(event: PointerEvent, id: string) {
    dragged = id;
    (event.currentTarget as HTMLElement).setPointerCapture(event.pointerId);
  }

  function dragTo(event: PointerEvent) {
    if (!dragged || !list) return;
    // Offsets are the final places, also while rows still move there.
    const y = event.clientY - list.getBoundingClientRect().top;
    const rows = [...list.children] as HTMLElement[];
    const to = rows.findIndex((row) => y < row.offsetTop + row.offsetHeight);
    move(dragged, to < 0 ? rows.length - 1 : to);
  }

  function drop() {
    if (!dragged) return;
    dragged = "";
    save();
  }

  const titleOf = (id: string) => active.find((m) => m.id === id)?.title ?? id;

  function replaced(mod: Mod) {
    const lines = conflicts
      .filter((c) => c.mod === mod.id)
      .map((c) => `Replaces a change of ${titleOf(c.over)} in ${c.file}`);
    return [...new Set(lines)];
  }
</script>

{#snippet refreshProblem()}
  <p>The list of mods could not be loaded. {refreshError}</p>
  <button class="button" disabled={refreshing} onclick={onrefresh}>Try again</button>
{/snippet}

<svelte:window onpointermove={dragTo} onpointerup={drop} onpointercancel={drop} />

<div class="page">
  <header>
    <div class="title">
      <h1>{game.name}</h1>
      <p title={game.dir}>{game.place}</p>
    </div>
    <button class="play" disabled={game.running || busy !== "" || problem !== ""} onclick={() => afterSaving(onplay)}>
      {#if game.running}
        Running
      {:else if busy === "play"}
        <Icon name="loader" size={22} spin />Starting
      {:else}
        <Icon name="play" size={22} />Play
      {/if}
    </button>
  </header>

  <div class="scroll">
    {#each problems as text}
      <div class="problem" role="status"><Icon name="warning" /><p>{text}</p></div>
    {/each}

    {#if active.length + inactive.length === 0}
      <div class="empty">
        {#if refreshing}
          <p>Loading the list of mods</p>
        {:else if refreshError}
          {@render refreshProblem()}
        {:else}
          <p>There are no mods for this game yet.</p>
          <button class="button" onclick={() => Backend.OpenModsFolder(game.id).catch(onerror)}>
            <Icon name="folderOpen" />Open mods folder
          </button>
        {/if}
      </div>
    {:else}
      <section>
        <div class="heading">
          <h2>Active mods</h2>
          <span class="hint" title="When two mods change the same thing, the lower one counts."><Icon name="info" size={16} /></span>
          <span class="space"></span>
          <button class="icon-button" title="Open mods folder" aria-label="Open mods folder" onclick={() => Backend.OpenModsFolder(game.id).catch(onerror)}>
            <Icon name="folderOpen" />
          </button>
        </div>
        {#if active.length === 0}
          <p class="none">The game starts without mods.</p>
        {/if}
        <ul bind:this={list}>
          {#each active as mod, i (mod.id)}
            <li animate:flip={{ duration: 150 }}>
              <ModRow
                {mod}
                active
                dragged={dragged === mod.id}
                notes={replaced(mod)}
                changing={isChanging(mod)}
                locked={game.running}
                ondownload={() => afterSaving(() => ondownload(mod.id))}
                ontoggle={() => toggle(mod)}
                ondrag={(event) => drag(event, mod.id)}
                onmove={(by) => {
                  move(mod.id, i + by);
                  save();
                }}
              />
            </li>
          {/each}
        </ul>
      </section>

      {#if inactive.length > 0 || refreshError}
        <section>
          <div class="heading"><h2>More mods</h2></div>
          {#if refreshError}<div class="refresh">{@render refreshProblem()}</div>{/if}
          <ul>
            {#each inactive as mod (mod.id)}
              <li animate:flip={{ duration: 150 }}>
                <ModRow
                  {mod}
                  changing={isChanging(mod)}
                  locked={game.running}
                  ontoggle={() => toggle(mod)}
                  ondownload={() => afterSaving(() => ondownload(mod.id))}
                  onremove={() => afterSaving(() => onremove(mod.id))}
                />
              </li>
            {/each}
          </ul>
        </section>
      {/if}
    {/if}
  </div>
</div>

<style>
  .page {
    display: flex;
    flex-direction: column;
    height: 100%;
  }

  header {
    display: flex;
    align-items: center;
    gap: 24px;
    padding: 28px var(--page) 20px;
    --wails-draggable: drag;
  }

  .title {
    flex: 1;
    min-width: 0;
  }

  .title p {
    margin-top: 4px;
    color: var(--muted);
    overflow: hidden;
    text-overflow: ellipsis;
    white-space: nowrap;
  }

  .play {
    display: flex;
    align-items: center;
    justify-content: center;
    gap: 10px;
    min-width: 136px;
    height: 48px;
    padding: 0 24px;
    border-radius: 12px;
    font: 22px/1 "Lilita One", system-ui, sans-serif;
    color: #fff;
    background: var(--accent);
    --wails-draggable: no-drag;
  }

  .play:hover:not(:disabled) {
    background: var(--accent-strong);
  }

  .play:disabled {
    opacity: 0.6;
  }

  .scroll {
    flex: 1;
    overflow-y: auto;
    padding: 0 var(--page) var(--page);
  }

  .problem {
    display: flex;
    gap: 12px;
    margin-bottom: 16px;
    color: var(--warning);
  }

  .problem p {
    overflow-wrap: anywhere;
    user-select: text;
    -webkit-user-select: text;
  }

  .heading {
    display: flex;
    align-items: center;
    gap: 6px;
    height: 32px;
    margin-bottom: var(--gap);
  }

  .hint {
    display: grid;
    color: var(--muted);
  }

  .space {
    flex: 1;
  }

  section + section {
    margin-top: 24px;
  }

  ul {
    position: relative;
    display: grid;
    gap: var(--gap);
    padding: 0;
    list-style: none;
  }

  .refresh {
    display: flex;
    align-items: center;
    justify-content: space-between;
    gap: 16px;
    margin-bottom: 16px;
    color: var(--muted);
  }

  .refresh :global(.button) {
    flex: none;
  }

  .refresh p,
  .empty p {
    overflow-wrap: anywhere;
  }

  .none {
    color: var(--muted);
  }

  .empty {
    display: grid;
    justify-items: center;
    gap: 16px;
    padding-top: 96px;
    color: var(--muted);
  }
</style>
