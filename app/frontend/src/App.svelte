<script lang="ts">
  import { Events, System } from "@wailsio/runtime";
  import { SvelteSet } from "svelte/reactivity";
  import { App as Backend, type State } from "../bindings/github.com/SKevo18/idlemod/app";
  import GameView from "./GameView.svelte";
  import Icon from "./Icon.svelte";
  import Settings from "./Settings.svelte";
  import Sidebar from "./Sidebar.svelte";

  let current: State = $state({
    games: [],
    wine: { program: "", prefix: "" },
    needsWine: false,
  });
  let settings = $state(false);
  let selected = $state("");
  let error = $state("");
  // What runs at the moment. Scanning is the first thing that happens.
  let busy: "" | "scan" | "play" = $state("scan");
  let refreshing = $state(false);
  let refreshError = $state("");
  const changing = new SvelteSet<string>(); // the mods that are downloaded or removed at the moment

  const games = $derived(current.games ?? []);
  const game = $derived(games.find((g) => g.dir === selected) ?? games[0]);

  async function run(name: typeof busy, action: () => Promise<State>) {
    busy = name;
    error = "";
    try {
      current = await action();
    } catch (e) {
      error = message(e);
    } finally {
      busy = "";
    }
  }

  // Without internet, everything else still works, so this has no part in busy.
  async function refreshMods() {
    refreshing = true;
    refreshError = "";
    try {
      current = await Backend.RefreshMods();
    } catch (e) {
      refreshError = message(e);
    } finally {
      refreshing = false;
    }
  }

  async function change(gameID: string, modID: string, action: typeof Backend.DownloadMod) {
    const key = `${gameID}/${modID}`;
    changing.add(key);
    error = "";
    try {
      current = await action(gameID, modID);
    } catch (e) {
      error = message(e);
    } finally {
      changing.delete(key);
    }
  }

  async function scan() {
    await run("scan", Backend.Scan);
    await refreshMods();
  }

  function message(e: unknown) {
    const text = e instanceof Error ? e.message : String(e);
    return text.charAt(0).toUpperCase() + text.slice(1);
  }

  $effect(() => {
    void scan();
    return Events.On("changed", async () => {
      current = await Backend.State();
    });
  });
</script>

<div class={["window", { mac: System.IsMac() }]}>
  <Sidebar
    {games}
    selected={game?.dir}
    scanning={busy === "scan" || refreshing}
    onselect={(dir) => (selected = dir)}
    onadd={() => run("", Backend.AddFolder)}
    onscan={scan}
    onsettings={current.needsWine ? () => (settings = true) : undefined}
  />
  <main>
    {#if game}
      {#key game.dir}
        <GameView
          {game}
          {busy}
          {refreshing}
          {refreshError}
          {changing}
          onplay={() => run("play", () => Backend.Play(game.dir))}
          onrefresh={refreshMods}
          ondownload={(id) => change(game.id, id, Backend.DownloadMod)}
          onremove={(id) => change(game.id, id, Backend.RemoveMod)}
          onerror={(e) => (error = message(e))}
        />
      {/key}
    {:else if busy !== "scan" && !error}
      <div class="empty">
        <h1>No games found</h1>
        <p>Choose the folder where a Moorhuhn game is installed.</p>
        <button class="button" onclick={() => run("", Backend.AddFolder)}>
          <Icon name="folderPlus" />Choose folder
        </button>
      </div>
    {/if}
  </main>
  {#if settings}
    <Settings
      wine={current.wine}
      onsaved={(state) => {
        current = state;
        error = "";
      }}
      onclose={() => (settings = false)}
    />
  {/if}
  {#if error}
    <div class="error" role="alert">
      <Icon name="warning" />
      <p>{error}</p>
      <button aria-label="Close" onclick={() => (error = "")}><Icon name="close" /></button>
    </div>
  {/if}
</div>

<style>
  .window {
    display: grid;
    grid-template-columns: 240px minmax(0, 1fr);
    height: 100%;
    --top: 20px;
  }

  /* The buttons of a macOS window are on top of the sidebar. */
  .mac {
    --top: 48px;
  }

  main {
    min-height: 0;
  }

  .empty {
    display: grid;
    place-content: center;
    justify-items: center;
    gap: 16px;
    height: 100%;
    color: var(--muted);
  }

  .empty h1 {
    color: var(--ink);
  }

  .error {
    position: fixed;
    inset: auto var(--page) 20px calc(240px + var(--page));
    display: flex;
    gap: 12px;
    padding: 12px 16px;
    border-radius: 10px;
    color: #fff;
    background: #9c2710;
    box-shadow: 0 6px 24px rgb(0 0 0 / 0.3);
  }

  .error p {
    flex: 1;
    overflow-wrap: anywhere;
    user-select: text;
    -webkit-user-select: text;
  }
</style>
