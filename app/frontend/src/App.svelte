<script lang="ts">
  import { Events, System } from "@wailsio/runtime";
  import { SvelteSet } from "svelte/reactivity";
  import { App as Backend, type State } from "../bindings/github.com/moorhuhn-os/restomod/app";
  import type { Game, Mod } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
  import GameView from "./GameView.svelte";
  import Icon from "./Icon.svelte";
  import { messageOf } from "./errors";
  import RemoveGame from "./RemoveGame.svelte";
  import Settings from "./Settings.svelte";
  import Sidebar from "./Sidebar.svelte";
  import type { Values } from "./values";

  let current: State = $state({
    games: [],
    wine: { program: "", prefix: "" },
    needsWine: false,
  });
  let settings = $state(false);
  let removing: Game | undefined = $state(); // the game that the user wants to remove
  let selected = $state("");
  let error = $state("");
  // What runs at the moment. Scanning is the first thing that happens.
  let busy: "" | "scan" | "play" = $state("scan");
  let refreshing = $state(false);
  let refreshError = $state("");
  const changing = new SvelteSet<string>(); // the mods that are downloaded or removed at the moment

  const games = $derived(current.games ?? []);
  const game = $derived(games.find((g) => g.dir === selected) ?? games[0]);

  let saving: Promise<void> = Promise.resolve(); // ends when the backend has all changes of the mods so far
  let changes = 0;

  const DELAY = 300; // in milliseconds, because a slider has many values until it stops
  const unsaved = new Map<string, () => Promise<void>>(); // saves the last values of a mod
  let savedValues = $state(0);
  let timer = 0;

  function save(action: () => Promise<void>) {
    saving = saving.then(async () => {
      try {
        await action();
      } catch (e) {
        error = messageOf(e);
        void load(Backend.State); // what is really saved
      }
    });
  }

  // The app shows a change at once and saves it in the background, one after the other.
  function setMods(game: Game, active: Mod[]) {
    const ids = active.map((m) => m.id);
    const all = [...(game.active ?? []), ...(game.inactive ?? [])];
    game.active = active;
    game.inactive = all.filter((m) => !ids.includes(m.id));
    changes++;
    save(() => Backend.SetMods(game.dir, ids));
  }

  function setValues({ dir }: Game, mod: Mod, values: Values) {
    const { id } = mod;
    mod.values = values;
    changes++;
    unsaved.set(`${dir}/${id}`, async () => {
      await Backend.SetValues(dir, id, values);
      savedValues++;
    });
    clearTimeout(timer);
    timer = window.setTimeout(saveValues, DELAY);
  }

  function saveValues() {
    for (const action of unsaved.values()) save(action);
    unsaved.clear();
  }

  // Runs an action of the backend and shows the state that it returns. The action sees all changes of the user, and a
  // state from before the last change is not shown.
  async function load(action: () => Promise<State>) {
    for (;;) {
      for (let last; last !== saving; ) {
        saveValues();
        last = saving;
        await last;
      }
      const seen = changes;
      const state = await action();
      if (seen === changes) {
        current = state;
        return;
      }
      action = Backend.State;
    }
  }

  async function run(name: typeof busy, action: () => Promise<State>) {
    busy = name;
    error = "";
    try {
      await load(action);
    } catch (e) {
      error = messageOf(e);
    } finally {
      busy = "";
    }
  }

  // Without internet, everything else still works, so this has no part in busy.
  async function refreshMods() {
    refreshing = true;
    refreshError = "";
    try {
      await load(Backend.RefreshMods);
    } catch (e) {
      refreshError = messageOf(e);
    } finally {
      refreshing = false;
    }
  }

  async function change(gameID: string, modID: string, action: typeof Backend.DownloadMod) {
    const key = `${gameID}/${modID}`;
    changing.add(key);
    error = "";
    try {
      await load(() => action(gameID, modID));
    } catch (e) {
      error = messageOf(e);
    } finally {
      changing.delete(key);
    }
  }

  async function scan() {
    await run("scan", Backend.Scan);
    await refreshMods();
  }

  $effect(() => {
    void scan();
    const stops = [
      Events.On("changed", () => load(Backend.State)),
      Events.On("remove-game", (event) => (removing = games.find((g) => g.dir === event.data))),
    ];
    return () => stops.forEach((stop) => stop());
  });
</script>

<div class={["window", { mac: System.IsMac() }]}>
  <Sidebar
    {games}
    selected={game?.dir}
    scanning={busy === "scan" || refreshing}
    onselect={(dir) => (selected = dir)}
    onmenu={(dir, x, y) => void Backend.ShowGameMenu(dir, x, y)}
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
          {savedValues}
          onmods={(mods) => setMods(game, mods)}
          onvalues={(mod, values) => setValues(game, mod, values)}
          onplay={() => run("play", () => Backend.Play(game.dir))}
          onrefresh={refreshMods}
          ondownload={(id) => change(game.id, id, Backend.DownloadMod)}
          onremove={(id) => change(game.id, id, Backend.RemoveMod)}
          onerror={(e) => (error = messageOf(e))}
        />
      {/key}
    {:else if busy !== "scan" && !error}
      <div class="empty">
        <h1>No games found</h1>
        <p>
          Restomod looked for supported games in the usual places.<br />
          You can also add them manually.
        </p>
        <button class="button" onclick={() => run("", Backend.AddFolder)}>
          <Icon name="folderPlus" />Add folder
        </button>
      </div>
    {/if}
  </main>
  {#if settings}
    <Settings
      wine={current.wine}
      onsave={async (program, prefix) => {
        await load(() => Backend.SetWine(program, prefix));
        error = "";
      }}
      onclose={() => (settings = false)}
    />
  {/if}
  {#if removing}
    <RemoveGame
      game={removing}
      hasCopy={games.filter((g) => g.id === removing?.id).length > 1}
      onremove={(dir) => load(() => Backend.RemoveGame(dir))}
      onclose={() => (removing = undefined)}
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

  .empty p {
    text-align: center;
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
