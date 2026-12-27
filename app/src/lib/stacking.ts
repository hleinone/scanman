// Several pages' scans drawn on top of each other as one picture. A full-size scan takes tens
// of megabytes once decoded, so each is drawn into the picture and let go of, one at a time,
// rather than all being kept in the window.

/** The most scans drawn on top of each other: of more, each would weigh too little to be seen. */
export const MOST_LAYERS = 60;

/** At most `most` of `items`, evenly spread, the first and the last among them. */
export function spread<T>(items: readonly T[], most: number): T[] {
  if (items.length <= most) return [...items];
  if (most < 2) return items.slice(0, most);
  return Array.from({ length: most }, (_, i) => items[Math.round((i * (items.length - 1)) / (most - 1))]);
}

/** The picture's longest side at most, in pixels. */
const MOST_PIXELS = 2400;

/** How much the picture is made smaller than what it shows (`w` × `h`); never larger. */
export function pictureScale(w: number, h: number): number {
  return Math.min(1, MOST_PIXELS / Math.max(w, h, 1));
}

/** A scan's place in the picture: its size there, then a CSS transform. */
export interface Placed { w: number; h: number; transform?: string }
export interface Layer { src: string; place: (own: { w: number; h: number }) => Placed | null }

async function load(src: string): Promise<HTMLImageElement | null> {
  const img = new Image();
  img.src = src;
  try { await img.decode(); return img; } catch { return null; }
}

/** Draws `layers` (the first one at the bottom) into `canvas`, each weighing the same, as they
 * load; `stopped` ends it. A scan that can't be loaded is left out. */
export async function drawLayers(canvas: HTMLCanvasElement, layers: Layer[], scale: number, stopped: () => boolean) {
  const context = canvas.getContext("2d");
  if (!context) return;
  let drawn = 0;
  // The next one loads while this one is drawn.
  let next = layers.length ? load(layers[0].src) : null;
  for (let i = 0; i < layers.length; i++) {
    const img = await next;
    if (stopped()) return;
    next = i + 1 < layers.length ? load(layers[i + 1].src) : null;
    const placed = img && layers[i].place({ w: img.naturalWidth, h: img.naturalHeight });
    if (!img || !placed) continue;
    context.setTransform(new DOMMatrix(`scale(${scale}) ${placed.transform ?? ""}`));
    context.globalAlpha = 1 / ++drawn;
    context.drawImage(img, 0, 0, placed.w, placed.h);
  }
}
