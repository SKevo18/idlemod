<script lang="ts">
  import type { Mod } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
  import type { Setting } from "../bindings/github.com/moorhuhn-os/restomod/internal/mod";
  import Choice from "./Choice.svelte";
  import Icon from "./Icon.svelte";
  import NumberSetting from "./NumberSetting.svelte";
  import Switch from "./Switch.svelte";
  import { changedOnly, isChanged, isSame, type Values } from "./values";

  let { mod, gameID, locked, onvalues }: {
    mod: Mod;
    gameID: string;
    locked: boolean;
    onvalues: (values: Values) => void; // only the changed ones
  } = $props();

  const ORIGINAL = "original";
  const CUSTOM = "custom";
  const MANY = 6; // fewer settings need only one column
  const hasRaces = (id: string) => /^mhk_[1-4]$/.test(id); // against others, online

  const id = $props.id();
  const settings = $derived(mod.settings ?? []);
  const values: Values = $derived(mod.values ?? {});
  const all: Values = $derived({ ...Object.fromEntries(settings.map((s) => [s.id, s.default])), ...values });
  const presets = $derived(
    (mod.presets ?? []).map((preset, i) => ({
      value: String(i),
      name: preset.name,
      values: changedOnly(settings, preset.values ?? {}),
    })),
  );
  const preset = $derived(
    isChanged(mod) ? (presets.find((p) => isSame(p.values, values))?.value ?? CUSTOM) : ORIGINAL,
  );
  const choices = $derived([
    { value: ORIGINAL, name: "Original" },
    ...presets,
    ...(preset === CUSTOM ? [{ value: CUSTOM, name: "Custom" }] : []),
  ]);

  // Settings without a group come first, because they have no heading.
  const groups = $derived.by(() => {
    const groups = new Map<string, Setting[]>([["", []]]);
    for (const s of settings) groups.set(s.group, [...(groups.get(s.group) ?? []), s]);
    return [...groups].filter(([, settings]) => settings.length > 0);
  });

  function choose(value: string) {
    if (value !== CUSTOM) onvalues(presets.find((p) => p.value === value)?.values ?? {});
  }

  function set(setting: Setting, value: unknown) {
    onvalues(changedOnly(settings, { ...values, [setting.id]: value }));
  }
</script>

<div class="panel">
  <fieldset disabled={locked} class={{ many: settings.length >= MANY }} aria-label="Settings of {mod.title}">
    <div class="presets">
      <Choice value={preset} options={choices} label="Preset" onvalue={choose} />
      <button type="button" class="button secondary" disabled={!isChanged(mod)} onclick={() => onvalues({})}>
        Reset
      </button>
    </div>
    {#each groups as [name, settings] (name)}
      <section>
        {#if name}<h3>{name}</h3>{/if}
        {#each settings as setting (setting.id)}
          <div class={["setting", { toggle: typeof setting.default === "boolean" }]}>
            <div class="name">
              <label for="{id}-{setting.id}">{setting.name}</label>
              {#if setting.hint}<span class="hint" title={setting.hint}><Icon name="info" size={16} /></span>{/if}
            </div>
            {#if typeof setting.default === "boolean"}
              <Switch
                id="{id}-{setting.id}"
                on={all[setting.id]}
                label={setting.name}
                ontoggle={() => set(setting, !all[setting.id])}
              />
            {:else if typeof setting.default === "string"}
              <Choice
                id="{id}-{setting.id}"
                value={all[setting.id]}
                options={setting.options ?? []}
                label={setting.name}
                onvalue={(value) => set(setting, value)}
              />
            {:else}
              <NumberSetting
                id="{id}-{setting.id}"
                {setting}
                value={all[setting.id]}
                onvalue={(value) => set(setting, value)}
              />
            {/if}
          </div>
        {/each}
      </section>
    {/each}
    {#if mod.unfair && isChanged(mod) && hasRaces(gameID)}
      <p class="unfair">With these values, time trials do not count and public lobbies are closed.</p>
    {/if}
  </fieldset>
</div>

<style>
  .panel {
    container-type: inline-size;
    padding: 6px 16px 16px;
  }

  fieldset {
    display: grid;
    gap: 20px;
    min-width: 0;
    max-width: 560px;
    padding: 0;
    border: 0;
  }

  fieldset:disabled {
    opacity: 0.5;
  }

  /* The fieldset is already pale. */
  fieldset:disabled :global(button:disabled) {
    opacity: 1;
  }

  .many {
    max-width: none;
  }

  .presets {
    display: flex;
    gap: 8px;
  }

  .presets > :global(span) {
    width: 220px;
  }

  .presets .button {
    height: 32px;
    background: var(--ground);
  }

  .presets .button:hover:not(:disabled) {
    background: color-mix(in srgb, var(--ink) 12%, var(--ground));
  }

  section {
    display: grid;
    gap: 8px 32px;
  }

  h3 {
    grid-column: 1 / -1;
    font-size: inherit;
    font-weight: 600;
  }

  .setting {
    display: grid;
    grid-template-columns: minmax(0, 2fr) minmax(0, 3fr);
    align-items: center;
    gap: 16px;
    min-height: 32px;
  }

  .toggle {
    grid-template-columns: minmax(0, 1fr) auto;
  }

  .name {
    display: flex;
    align-items: center;
    gap: 6px;
  }

  label {
    min-width: 0;
    overflow-wrap: anywhere;
  }

  .unfair {
    color: var(--muted);
  }

  @container (min-width: 720px) {
    .many section {
      grid-template-columns: repeat(2, minmax(0, 1fr));
    }
  }
</style>
