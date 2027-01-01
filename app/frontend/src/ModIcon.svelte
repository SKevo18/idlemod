<script lang="ts">
  import type { Mod } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
  import { symbolOf } from "./categories";

  let { gameID, mod }: { gameID: string; mod: Mod } = $props();

  const address = $derived(mod.icon && `/mod-icons/${gameID}/${encodeURIComponent(mod.id)}?${mod.icon}`);
  let broken = $state(""); // an address without a picture, for example because there is no internet
</script>

{#if address && address !== broken}
  <img src={address} alt="" onerror={() => (broken = address)} />
{:else}
  <span aria-hidden="true">{@html symbolOf(mod.category)}</span>
{/if}

<style>
  img,
  span {
    flex: none;
    width: 48px;
    height: 48px;
    border-radius: 10px;
  }

  img {
    object-fit: contain;
  }

  span {
    display: grid;
    place-items: center;
    color: var(--muted);
    background: var(--empty);
  }

  span :global(svg) {
    width: 22px;
    height: 22px;
  }
</style>
