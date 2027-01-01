<script lang="ts">
  let { on, label, id, disabled = false, ontoggle }: {
    on: boolean;
    label: string;
    id?: string;
    disabled?: boolean;
    ontoggle: () => void;
  } = $props();
</script>

<button {id} type="button" role="switch" aria-checked={on} aria-label={label} {disabled} onclick={ontoggle}></button>

<style>
  button {
    position: relative;
    flex: none;
    width: 40px;
    height: 24px;
    border-radius: 12px;
    background: var(--off);
    transition: background 0.15s;
  }

  button::after {
    content: "";
    position: absolute;
    inset: 3px auto auto 3px;
    width: 18px;
    height: 18px;
    border-radius: 50%;
    background: #fff;
    transition: translate 0.15s;
  }

  button[aria-checked="true"] {
    background: var(--on);
  }

  button[aria-checked="true"]::after {
    translate: 16px;
  }

  button:disabled {
    opacity: 0.4;
  }
</style>
