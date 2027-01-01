<script lang="ts">
  import { tick } from "svelte";
  import { flip } from "svelte/animate";
  import { SvelteSet } from "svelte/reactivity";
  import { crossfade } from "svelte/transition";
  import { App as Backend } from "../bindings/github.com/moorhuhn-os/restomod/app";
  import type { Game, Mod } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
  import type { Conflict } from "../bindings/github.com/moorhuhn-os/restomod/internal/mod";
  import { byCategory } from "./categories";
  import { messageOf } from "./errors";
  import Icon from "./Icon.svelte";
  import ModRow from "./ModRow.svelte";
  import Readme from "./Readme.svelte";
  import { isChanged, type Values } from "./values";

  let {
    game, busy, refreshing, refreshError, changing, savedValues, onmods, onvalues, onplay, onrefresh, ondownload,
    onremove, onerror,
  }: {
    game: Game;
    busy: string;
    refreshing: boolean;
    refreshError: string;
    changing: ReadonlySet<string>;
    savedValues: number; // goes up when the backend has new values of settings
    onmods: (active: Mod[]) => void; // in their order
    onvalues: (mod: Mod, values: Values) => void;
    onplay: () => void;
    onrefresh: () => void;
    ondownload: (id: string) => void;
    onremove: (id: string) => void;
    onerror: (error: unknown) => void;
  } = $props();

  let active: Mod[] = $derived(game.active ?? []); // while the user drags a mod, this already has the new order
  const inactive: Mod[] = $derived(game.inactive ?? []);
  let conflicts: Conflict[] = $state([]);
  let problem = $state("");
  let list: HTMLUListElement | undefined = $state();
  let dragged = $state("");
  let grip = 0; // the height of the part that the user holds, which is without the settings
  const opened = new SvelteSet<string>(); // the mods whose settings show
  // The width of the scrollbar, if it takes away room. The rows still end below the button for playing.
  let outer = $state(0);
  let inner = $state(0);
  let view = $state(0);
  const scrollbar = $derived(outer - inner);

  const problems = $derived([...(problem ? [problem] : []), ...(game.running ? [] : (game.problems ?? []))]);

  const MANY = 6; // fewer mods need no search
  const hasSearch = $derived(active.length + inactive.length >= MANY);
  let search = $state("");
  let searchField: HTMLInputElement | undefined = $state();
  const words = $derived(plain(search).split(/\s+/).filter((word) => word !== ""));
  const foundActive = $derived(active.filter(isFound));
  const groups = $derived(byCategory(inactive.filter(isFound)));

  // Texts without capitals and accents, so that "jager" finds "Jäger".
  function plain(text: string) {
    return text.normalize("NFD").replaceAll(/\p{M}/gu, "").toLowerCase();
  }

  function isFound(mod: Mod) {
    const text = plain(`${mod.title} ${mod.description} ${mod.author} ${mod.category}`);
    return words.every((word) => text.includes(word));
  }

  function shortcut(event: KeyboardEvent) {
    if (searchField && event.key === "f" && (event.metaKey || event.ctrlKey)) {
      event.preventDefault();
      searchField.select();
    }
  }

  // A mod moves to its new place, also from one list to another.
  const duration = matchMedia("(prefers-reduced-motion: reduce)").matches ? 0 : 200;
  const [send, receive] = crossfade({ duration });

  let checks = 0;

  $effect(() => {
    void savedValues;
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
      failure = messageOf(e);
    }
    if (number === checks) {
      conflicts = found;
      problem = failure;
    }
  }

  let reading = $state(""); // the mod whose README loads
  let readme: { title: string; html: string } | undefined = $state();

  // If the user asks for another README in the meantime, only that one opens.
  async function read(mod: Mod) {
    reading = mod.id;
    try {
      const html = await Backend.Readme(game.id, mod.id);
      if (reading === mod.id) readme = { title: mod.title, html };
    } catch (e) {
      if (reading === mod.id) onerror(e);
    } finally {
      if (reading === mod.id) reading = "";
    }
  }

  const isChanging = (mod: Mod) => changing.has(`${game.id}/${mod.id}`);

  function toggle(mod: Mod) {
    const others = active.filter((m) => m.id !== mod.id);
    const on = others.length === active.length;
    opened.delete(mod.id);
    onmods(on ? [...active, mod] : others);
    // Without changed settings, such a mod does nothing yet.
    if (on && !game.running && !mod.script && (mod.settings ?? []).length > 0 && !isChanged(mod)) void show(mod.id);
  }

  // show opens the settings of a mod when its row is in the new place.
  async function show(id: string) {
    await new Promise((done) => setTimeout(done, duration));
    if (!active.some((m) => m.id === id)) return;
    opened.add(id);
    await tick();
    const row = list?.children[foundActive.findIndex((m) => m.id === id)] as HTMLElement | undefined;
    row?.scrollIntoView({
      behavior: duration ? "smooth" : "auto",
      block: row.offsetHeight > view ? "start" : "nearest",
    });
  }

  function move(id: string, to: number) {
    const from = active.findIndex((m) => m.id === id);
    if (from < 0 || to < 0 || to >= active.length || to === from) return;
    const mods = [...active];
    mods.splice(to, 0, ...mods.splice(from, 1));
    active = mods;
  }

  function drag(event: PointerEvent, id: string) {
    const handle = event.currentTarget as HTMLElement;
    dragged = id;
    grip = handle.offsetHeight;
    handle.setPointerCapture(event.pointerId);
  }

  function dragTo(event: PointerEvent) {
    if (!dragged || !list) return;
    // Offsets are the final places, also while rows still move there.
    const y = event.clientY - list.getBoundingClientRect().top;
    const rows = [...list.children] as HTMLElement[];
    const from = active.findIndex((m) => m.id === dragged);
    const own = rows[from].offsetHeight;
    // Rows have different heights. The mod only moves when the pointer is still on it in the new place.
    const up = rows.findIndex((row, i) => i < from && y < row.offsetTop + Math.min(grip, row.offsetHeight));
    const down = rows.findLastIndex((row, i) => i > from && y >= row.offsetTop + row.offsetHeight - own);
    move(dragged, up < 0 ? down : up);
  }

  function drop() {
    if (!dragged) return;
    dragged = "";
    onmods(active);
  }

  const titleOf = (id: string) => active.find((m) => m.id === id)?.title ?? id;

  function notesOf(mod: Mod) {
    const lines = conflicts
      .filter((c) => c.mod === mod.id)
      .map((c) => `Replaces a change of ${titleOf(c.over)} in ${c.file}`);
    const version = game.otherVersion ? ["Made for another version of the game. It may not work."] : [];
    return [...version, ...new Set(lines)];
  }
</script>

{#snippet refreshProblem()}
  <p>The list of mods could not be loaded. {refreshError}</p>
  <button class="button" disabled={refreshing} onclick={onrefresh}>Try again</button>
{/snippet}

<svelte:window onpointermove={dragTo} onpointerup={drop} onpointercancel={drop} onkeydown={shortcut} />

<div class="page">
  <header>
    <div class="title">
      <h1>{game.name}</h1>
      <p title={game.dir}>{game.place}</p>
    </div>
    <button class="icon-button" title="Open mods folder" aria-label="Open mods folder" onclick={() => Backend.OpenModsFolder(game.id).catch(onerror)}>
      <Icon name="folderOpen" size={20} />
    </button>
    <button class="play" disabled={game.running || busy !== "" || problem !== ""} onclick={onplay}>
      {#if game.running}
        Running
      {:else if busy === "play"}
        <Icon name="loader" size={22} spin />Starting
      {:else}
        <Icon name="play" size={22} />Play
      {/if}
    </button>
  </header>

  {#if hasSearch}
    <div class="search">
      <Icon name="search" />
      <input
        type="search"
        placeholder="Search mods"
        aria-label="Search mods"
        spellcheck="false"
        autocomplete="off"
        bind:value={search}
        bind:this={searchField}
        onkeydown={(event) => event.key === "Escape" && (search = "")}
      />
      {#if search}
        <button class="icon-button" title="Clear" aria-label="Clear the search" onclick={() => (search = "")}><Icon name="close" /></button>
      {/if}
    </div>
  {/if}

  <div
    class="scroll"
    bind:offsetWidth={outer}
    bind:clientWidth={inner}
    bind:clientHeight={view}
    style:--scrollbar="{scrollbar}px"
  >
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
        {/if}
      </div>
    {:else}
      {#if refreshError}<div class="refresh">{@render refreshProblem()}</div>{/if}

      {#if foundActive.length > 0 || words.length === 0}
        <section>
          <h2>
            Active
            <span class="hint" title="When two mods change the same thing, the lower one counts."><Icon name="info" size={16} /></span>
          </h2>
          {#if active.length === 0}
            <p class="none">The game starts without mods.</p>
          {/if}
          <ul bind:this={list}>
            {#each foundActive as mod, i (mod.id)}
              <li in:receive={{ key: mod.id }} out:send={{ key: mod.id }} animate:flip={{ duration }}>
                <ModRow
                  {mod}
                  gameID={game.id}
                  active
                  dragged={dragged === mod.id}
                  notes={notesOf(mod)}
                  open={opened.has(mod.id)}
                  onopen={() => opened.delete(mod.id) || opened.add(mod.id)}
                  onvalues={(values) => onvalues(mod, values)}
                  reading={reading === mod.id}
                  changing={isChanging(mod)}
                  onreadme={() => read(mod)}
                  locked={game.running}
                  ondownload={() => ondownload(mod.id)}
                  ontoggle={() => toggle(mod)}
                  ondrag={words.length === 0 ? (event) => drag(event, mod.id) : undefined}
                  onmove={(by) => {
                    move(mod.id, i + by);
                    onmods(active);
                  }}
                />
              </li>
            {/each}
          </ul>
        </section>
      {/if}

      {#each groups as group (group.name)}
        <section>
          <h2>{group.name}</h2>
          <ul>
            {#each group.mods as mod (mod.id)}
              <li in:receive={{ key: mod.id }} out:send={{ key: mod.id }} animate:flip={{ duration }}>
                <ModRow
                  {mod}
                  gameID={game.id}
                  reading={reading === mod.id}
                  changing={isChanging(mod)}
                  onreadme={() => read(mod)}
                  locked={game.running}
                  ontoggle={() => toggle(mod)}
                  ondownload={() => ondownload(mod.id)}
                  onremove={() => onremove(mod.id)}
                />
              </li>
            {/each}
          </ul>
        </section>
      {/each}

      {#if words.length > 0 && foundActive.length + groups.length === 0}
        <div class="empty"><p>No mod matches your search.</p></div>
      {/if}
    {/if}
  </div>
</div>

{#if readme}
  <Readme {...readme} onclose={() => (readme = undefined)} {onerror} />
{/if}

<style>
  .page {
    display: flex;
    flex-direction: column;
    height: 100%;
  }

  header {
    display: flex;
    align-items: center;
    gap: 16px;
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

  header .icon-button {
    flex: none;
    width: 48px;
    height: 48px;
    border-radius: 12px;
    --wails-draggable: no-drag;
  }

  .search {
    display: flex;
    align-items: center;
    gap: 10px;
    flex: none;
    height: 44px;
    margin: 0 var(--page) 20px;
    padding: 0 6px 0 14px;
    border-radius: 10px;
    color: var(--muted);
    background: var(--raised);
  }

  .search:focus-within {
    outline: 2px solid var(--on);
  }

  input {
    flex: 1;
    min-width: 0;
    height: 100%;
    padding: 0;
    border: 0;
    outline: 0;
    font: inherit;
    color: var(--ink);
    background: none;
    appearance: none;
  }

  input::placeholder {
    color: var(--muted);
  }

  input::-webkit-search-cancel-button {
    display: none;
  }

  .search .icon-button:hover {
    background: var(--ground);
  }

  .scroll {
    flex: 1;
    overflow-y: auto;
    padding: 0 calc(var(--page) - var(--scrollbar)) var(--page) var(--page);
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

  h2 {
    display: flex;
    align-items: center;
    gap: 6px;
    height: 32px;
    margin-bottom: var(--gap);
  }

  section + section {
    margin-top: 24px;
  }

  ul {
    position: relative;
    display: grid;
    grid-template-columns: minmax(0, 1fr);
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
