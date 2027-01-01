<script lang="ts">
  import Icon from "./Icon.svelte";

  let { value, options, label, id, onvalue }: {
    value: string;
    options: { value: string; name: string }[];
    label: string;
    id?: string;
    onvalue: (value: string) => void;
  } = $props();
</script>

<span>
  <select {id} {value} aria-label={label} onchange={(event) => onvalue(event.currentTarget.value)}>
    {#each options as option (option.value)}
      <option value={option.value}>{option.name}</option>
    {/each}
  </select>
  <Icon name="chevronDown" size={16} />
</span>

<style>
  span {
    position: relative;
    display: grid;
    align-items: center;
    min-width: 0;
  }

  span > :global(span) {
    position: absolute;
    right: 10px;
    color: var(--muted);
    pointer-events: none;
  }

  select {
    width: 100%;
    height: 32px;
    padding: 0 34px 0 12px;
    border: 0;
    border-radius: 8px;
    font: inherit;
    color: inherit;
    text-overflow: ellipsis;
    background: var(--ground);
    appearance: none;
  }

  select:focus-visible {
    outline: 2px solid var(--on);
  }

  select:disabled {
    opacity: 1;
  }

  option {
    color: var(--ink);
    background: var(--raised);
  }
</style>
