<script lang="ts">
  import type { Setting } from "../bindings/github.com/moorhuhn-os/restomod/internal/mod";

  let { setting, value, id, onvalue }: {
    setting: Setting;
    value: number;
    id: string;
    onvalue: (value: number) => void;
  } = $props();

  const { min, max, step, unit } = $derived(setting);
  const original: number = $derived(setting.default);

  // The slider counts steps. The step next to the original value becomes that value, so that the user can always get
  // back to it.
  const last = $derived(Math.ceil((max - min) / step - 1e-6));
  const home = $derived(stepOf(original));
  const at = $derived(stepOf(value));

  function stepOf(number: number) {
    return number >= max ? last : Math.min(Math.round((number - min) / step), last);
  }

  function valueOf(count: number) {
    if (count === home) return original;
    return count === last ? max : Number((min + count * step).toPrecision(10));
  }

  function type(event: Event & { currentTarget: HTMLInputElement }) {
    const field = event.currentTarget;
    const typed = field.valueAsNumber;
    const next = Number.isNaN(typed) ? value : Math.min(Math.max(typed, min), max);
    field.value = String(next);
    if (next !== value) onvalue(next);
  }
</script>

<div class="number">
  <span
    class="slider"
    title="The original value is {original}{unit && ` ${unit}`}"
    style:--at={at / last}
    style:--home={home / last}
  >
    <input
      {id}
      type="range"
      min="0"
      max={last}
      step="1"
      value={at}
      aria-valuetext="{value} {unit}"
      oninput={(event) => onvalue(valueOf(event.currentTarget.valueAsNumber))}
    />
  </span>
  <span class="field">
    <input type="number" {min} {max} {step} {value} aria-label="{setting.name} as a number" onchange={type} />
    {#if unit}<span class="unit">{unit}</span>{/if}
  </span>
</div>

<style>
  .number {
    display: flex;
    align-items: center;
    gap: 12px;
  }

  .slider {
    --thumb: 16px;
    position: relative;
    flex: 1;
    min-width: 0;
    height: 24px;
  }

  /* The original value. */
  .slider::before {
    content: "";
    position: absolute;
    top: 5px;
    left: calc(var(--thumb) / 2 + (100% - var(--thumb)) * var(--home));
    width: 2px;
    height: 14px;
    border-radius: 1px;
    translate: -50%;
    background: var(--muted);
  }

  input {
    margin: 0;
    padding: 0;
    border: 0;
    outline: 0;
    font: inherit;
    color: inherit;
    background: none;
    appearance: none;
  }

  input[type="range"] {
    position: absolute;
    inset: 0;
    width: 100%;
    height: 100%;
  }

  input[type="range"]::-webkit-slider-runnable-track {
    --end: calc(var(--thumb) / 2 + (100% - var(--thumb)) * var(--at));
    height: 4px;
    border-radius: 2px;
    background: linear-gradient(to right, var(--on) var(--end), var(--off) var(--end));
  }

  input[type="range"]::-webkit-slider-thumb {
    width: var(--thumb);
    height: var(--thumb);
    margin-top: -6px;
    border-radius: 50%;
    background: var(--on);
    appearance: none;
  }

  input[type="range"]:focus-visible::-webkit-slider-thumb {
    outline: 2px solid var(--on);
    outline-offset: 2px;
  }

  .field {
    display: flex;
    align-items: center;
    gap: 4px;
    flex: none;
    width: 92px;
    height: 32px;
    padding: 0 10px;
    border-radius: 8px;
    background: var(--ground);
  }

  .field:focus-within {
    outline: 2px solid var(--on);
  }

  input[type="number"] {
    flex: 1;
    min-width: 0;
    height: 100%;
    text-align: right;
    font-variant-numeric: tabular-nums;
    appearance: textfield;
    user-select: text;
    -webkit-user-select: text;
  }

  input[type="number"]::-webkit-inner-spin-button {
    display: none;
  }

  .unit {
    flex: none;
    color: var(--muted);
  }
</style>
