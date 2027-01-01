import type { Mod } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";
import type { Setting } from "../bindings/github.com/moorhuhn-os/restomod/internal/mod";

export type Values = { [id in string]?: any };

// Only the values that are not the ones of the game, as the backend keeps them.
export function changedOnly(settings: Setting[], values: Values): Values {
  const changed = settings.filter((s) => values[s.id] !== undefined && values[s.id] !== s.default);
  return Object.fromEntries(changed.map((s) => [s.id, values[s.id]]));
}

export const isChanged = (mod: Mod) => Object.keys(mod.values ?? {}).length > 0;

export function isSame(a: Values, b: Values) {
  const ids = Object.keys(a);
  return ids.length === Object.keys(b).length && ids.every((id) => a[id] === b[id]);
}
