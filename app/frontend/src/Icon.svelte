<script lang="ts">
  import { icons } from "./icons";

  let { name, size = 18, spin = false }: { name: keyof typeof icons; size?: number; spin?: boolean } = $props();
</script>

<span class={{ spin }} style:--size="{size}px" aria-hidden="true">{@html icons[name]}</span>

<style>
  span {
    display: inline-grid;
    flex: none;
    width: var(--size);
    height: var(--size);
  }

  span :global(svg) {
    width: 100%;
    height: 100%;
  }

  .spin {
    animation: spin 1s linear infinite;
  }

  @keyframes spin {
    to {
      rotate: 360deg;
    }
  }
</style>
