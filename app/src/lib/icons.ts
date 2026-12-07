// The buttons' icons, drawn on a 16 × 16 grid (or `grid`) with 1.5 strokes (a few filled);
// `dy` moves one whose ink isn't centred on the grid. Icon.svelte shows one.
export const ICONS = {
  /** ✦ AI assist. */
  sparkle: { dy: 0.6, fill: "M8 1.2c.5 3.6 1.8 5 5.6 5.6v.4c-3.8.6-5.1 2-5.6 5.6h-.4C7 9.2 5.8 7.8 2 7.2v-.4C5.8 6.2 7 4.8 7.6 1.2z" },
  // These four are Lucide's, on its 24 × 24 grid (https://lucide.dev): ISC licence, its
  // text in lucideLicense.ts and shown in About.
  /** Preview: Lucide's eye. */
  preview: { grid: 24, stroke: "M2.062 12.348a1 1 0 0 1 0-.696 10.75 10.75 0 0 1 19.876 0 1 1 0 0 1 0 .696 10.75 10.75 0 0 1-19.876 0 M15 12a3 3 0 1 1-6 0 3 3 0 1 1 6 0z" },
  /** ‹ Lucide's chevron-left. */
  chevronLeft: { grid: 24, stroke: "m15 18-6-6 6-6" },
  /** › Lucide's chevron-right. */
  chevronRight: { grid: 24, stroke: "m9 18 6-6-6-6" },
  /** ▾ Lucide's chevron-down. */
  chevronDown: { grid: 24, stroke: "m6 9 6 6 6-6" },
  /** ▴ Lucide's chevron-up. */
  chevronUp: { grid: 24, stroke: "m18 15-6-6-6 6" },
  /** → Lucide's arrow-right. */
  arrowRight: { grid: 24, stroke: "M5 12h14 M12 5l7 7-7 7" },
  /** ↗ A link out: Lucide's arrow-up-right. */
  arrowUpRight: { grid: 24, stroke: "M7 7h10v10 M7 17 17 7" },
  /** Add Page: Lucide's file-plus, a page with a plus. */
  filePlus: { grid: 24, stroke: "M15 2H6a2 2 0 0 0-2 2v16a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7Z M14 2v4a2 2 0 0 0 2 2h4 M9 15h6 M12 18v-6" },
  /** Join Paragraphs Across Pages: Lucide's link. */
  link: { grid: 24, stroke: "M10 13a5 5 0 0 0 7.54.54l3-3a5 5 0 0 0-7.07-7.07l-1.72 1.71 M14 11a5 5 0 0 0-7.54-.54l-3 3a5 5 0 0 0 7.07 7.07l1.71-1.71" },
  /** ＋ Lucide's plus. */
  plus: { grid: 24, stroke: "M5 12h14 M12 5v14" },
  /** − Lucide's minus. */
  minus: { grid: 24, stroke: "M5 12h14" },
  /** ✕ Lucide's x. */
  x: { grid: 24, stroke: "M18 6 6 18 M6 6l12 12" },
  /** Replace: Lucide's replace. */
  replace: { grid: 24, stroke: "M14 4a1 1 0 0 1 1-1 M15 10a1 1 0 0 1-1-1 M21 4a1 1 0 0 0-1-1 M21 9a1 1 0 0 1-1 1 M3 7l3 3 3-3 M6 10V5a2 2 0 0 1 2-2h2 M4 14h5a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-5a1 1 0 0 1 1-1z" },
  /** Replace All: Lucide's replace-all. */
  replaceAll: { grid: 24, stroke: "M14 14a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1 M14 4a1 1 0 0 1 1-1 M15 10a1 1 0 0 1-1-1 M19 14a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1 M21 4a1 1 0 0 0-1-1 M21 9a1 1 0 0 1-1 1 M3 7l3 3 3-3 M6 10V5a2 2 0 0 1 2-2h2 M4 14h5a1 1 0 0 1 1 1v5a1 1 0 0 1-1 1H4a1 1 0 0 1-1-1v-5a1 1 0 0 1 1-1z" },
  /** Read Again: Lucide's scan-text. */
  scanText: { grid: 24, stroke: "M3 7V5a2 2 0 0 1 2-2h2 M17 3h2a2 2 0 0 1 2 2v2 M21 17v2a2 2 0 0 1-2 2h-2 M7 21H5a2 2 0 0 1-2-2v-2 M7 8h8 M7 12h10 M7 16h6" },
  /** Improve with AI: scan-text with the ✦ in place of its top right corner (the top line a
   * step shorter, clear of it). */
  scanTextAi: { grid: 24, stroke: "M3 7V5a2 2 0 0 1 2-2h2 M21 17v2a2 2 0 0 1-2 2h-2 M7 21H5a2 2 0 0 1-2-2v-2 M7 8h7 M7 12h10 M7 16h6",
    fill: "M 19.164 0.25 c 0.409 2.948 1.474 4.095 4.586 4.586 v 0.328 c -3.112 0.491 -4.177 1.638 -4.586 4.586 h -0.328 C 18.345 6.802 17.362 5.655 14.25 5.164 v -0.328 C 17.362 4.345 18.345 3.198 18.836 0.25 z" },
  /** ↺ Rotate left: Lucide's rotate-ccw-square. */
  rotateLeft: { grid: 24, dy: 1, stroke: "M20 9V7a2 2 0 0 0-2-2h-6 M15 2l-3 3 3 3 M20 13v5a2 2 0 0 1-2 2H6a2 2 0 0 1-2-2V7a2 2 0 0 1 2-2h2" },
  /** ↻ Rotate right: Lucide's rotate-cw-square. */
  rotateRight: { grid: 24, dy: 1, stroke: "M12 5H6a2 2 0 0 0-2 2v3 M9 8l3-3-3-3 M4 14v4a2 2 0 0 0 2 2h12a2 2 0 0 0 2-2V7a2 2 0 0 0-2-2h-2" },
  /** ✕ Remove. */
  close: { stroke: "M3.5 3.5l9 9 M12.5 3.5l-9 9" },
  /** ↗ Export. */
  export: { stroke: "M5 3.5h7.5V11 M12.5 3.5l-9 9" },
  /** ⓘ Details: Lucide's info. */
  info: { grid: 24, stroke: "M22 12a10 10 0 1 1-20 0 10 10 0 1 1 20 0z M12 16v-4 M12 8h.01" },
  /** ⇆ Compare. */
  compare: { stroke: "M2.5 5.5h10 M10 3l2.5 2.5L10 8 M13.5 10.5h-10 M6 8l-2.5 2.5L6 13" },
  /** ⤢ Fit Page. */
  fitPage: { stroke: "M9.5 2h4.5v4.5 M14 2 9.5 6.5 M6.5 14H2V9.5 M2 14l4.5-4.5" },
  /** ↔ Fit Width. */
  fitWidth: { stroke: "M1.5 8h13 M4.5 5 1.5 8l3 3 M11.5 5l3 3-3 3" },
  /** ＋▢ Add Image Area. */
  // Lucide image-plus.
  addArea: { grid: 24, stroke: "M16 5h6 M19 2v6 M21 11.5V19a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h7.5 M21 15l-3.086-3.086a2 2 0 0 0-2.828 0L6 21 M11 9a2 2 0 1 1-4 0 2 2 0 1 1 4 0z" },
  /** ▢ Page Area. */
  area: { stroke: "M3 2h10v12H3z" },
  /** ⎙ Rescan. */
  rescan: { stroke: "M4.5 6V1.8h7V6 M2 6h12v5.5h-2.5 M4.5 11.5H2 M4.5 9.5h7v4.7h-7z" },
} as const;
export type IconName = keyof typeof ICONS;
export const isIconName = (name: string): name is IconName => name in ICONS;

interface IconShape { stroke?: string; fill?: string; dy?: number; grid?: number }
export const shape = (name: IconName) => ICONS[name] as IconShape;

/** An icon as an element, for UI built without Svelte (the Find bar). */
export function iconElement(name: IconName): SVGSVGElement {
  const icon = shape(name);
  const grid = icon.grid ?? 16;
  const ns = "http://www.w3.org/2000/svg";
  const make = (tag: string, attributes: Record<string, string>) => {
    const el = document.createElementNS(ns, tag);
    for (const [k, v] of Object.entries(attributes)) el.setAttribute(k, v);
    return el;
  };
  const svg = make("svg", { class: "icon-svg", viewBox: `0 0 ${grid} ${grid}`, "aria-hidden": "true" }) as SVGSVGElement;
  const g = make("g", { transform: `translate(0 ${icon.dy ?? 0})` });
  if (icon.stroke) {
    g.append(make("path", { d: icon.stroke, fill: "none", stroke: "currentColor", "stroke-width": String((1.5 * grid) / 16), "stroke-linecap": "round", "stroke-linejoin": "round" }));
  }
  if (icon.fill) g.append(make("path", { d: icon.fill, fill: "currentColor" }));
  svg.append(g);
  return svg;
}
