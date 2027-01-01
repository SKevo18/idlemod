import cheats from "lucide-static/icons/wand-sparkles.svg?raw";
import fixes from "lucide-static/icons/wrench.svg?raw";
import gameplay from "lucide-static/icons/gauge.svg?raw";
import graphics from "lucide-static/icons/palette.svg?raw";
import items from "lucide-static/icons/gift.svg?raw";
import language from "lucide-static/icons/languages.svg?raw";
import online from "lucide-static/icons/globe.svg?raw";
import other from "lucide-static/icons/puzzle.svg?raw";
import sound from "lucide-static/icons/volume-2.svg?raw";
import type { Mod } from "../bindings/github.com/moorhuhn-os/restomod/internal/library";

// The categories that mods/README.md names, in the order of the app, with the symbol for mods without a picture. The
// author of a mod can also use another category.
const symbols = new Map(
  Object.entries({
    Online: online, Gameplay: gameplay, Items: items, Cheats: cheats, Graphics: graphics, Sound: sound,
    Language: language, Fixes: fixes,
  }),
);
const names = [...symbols.keys()];
const OTHER = "Other";

function nameOf(category: string) {
  return names.find((name) => name.toLowerCase() === category.toLowerCase()) ?? (category || OTHER);
}

export const symbolOf = (category: string) => symbols.get(nameOf(category)) ?? other;

// The known categories come first, then the ones of the authors, and mods without a category are at the end.
function place(name: string) {
  const known = names.indexOf(name);
  return known >= 0 ? known : name === OTHER ? names.length + 1 : names.length;
}

export function byCategory(mods: Mod[]) {
  const groups = new Map<string, Mod[]>();
  for (const mod of mods) {
    const name = nameOf(mod.category);
    groups.set(name, [...(groups.get(name) ?? []), mod]);
  }
  return [...groups]
    .map(([name, mods]) => ({ name, mods: mods.sort((a, b) => a.title.localeCompare(b.title)) }))
    .sort((a, b) => place(a.name) - place(b.name) || a.name.localeCompare(b.name));
}
