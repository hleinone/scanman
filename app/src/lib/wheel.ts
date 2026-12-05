// What a wheel event over the scan should do: scrolling (a mouse wheel or a trackpad's two
// fingers) pans, and with ⌘ (Ctrl elsewhere) held it zooms at the pointer. A trackpad pinch
// arrives as a wheel event with ctrlKey, so it zooms too.
//
// With the key held, a mouse wheel notch zooms by a fixed step, about Preview's. A notch is
// told by deltaMode line or page, or by WebKit and Chromium's legacy `wheelDeltaY` in whole
// multiples of 120 with no sideways movement; anything else (a pinch, a trackpad) zooms
// smoothly by its pixel delta.

export interface WheelInput {
  deltaX: number;
  deltaY: number;
  deltaMode: number;
  ctrlKey: boolean;
  metaKey: boolean;
  wheelDeltaY?: number;
}

export type WheelAction = { kind: "zoom"; factor: number } | { kind: "pan"; dx: number; dy: number };

/** Zoom per wheel notch. */
export const NOTCH_ZOOM = 1.2;
/** At most this many notches count from one event (a fast spin comes as several at once). */
const MAX_NOTCHES = 4;

/** Wheel notches turned away from the user (positive: zoom in), or null when not notched. */
export function wheelNotches(e: WheelInput): number | null {
  if (e.deltaMode === 1) return -e.deltaY / 3; // lines; three per notch
  if (e.deltaMode === 2) return -e.deltaY; // pages
  if (e.deltaX !== 0 || e.wheelDeltaY === undefined || e.wheelDeltaY === 0) return null;
  return e.wheelDeltaY % 120 === 0 ? e.wheelDeltaY / 120 : null;
}

export function wheelAction(e: WheelInput): WheelAction {
  if (e.ctrlKey || e.metaKey) {
    const notches = wheelNotches(e);
    if (notches !== null) return { kind: "zoom", factor: NOTCH_ZOOM ** Math.max(-MAX_NOTCHES, Math.min(MAX_NOTCHES, notches)) };
    return { kind: "zoom", factor: Math.exp(-e.deltaY * 0.01) };
  }
  const line = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? 400 : 1;
  return { kind: "pan", dx: -e.deltaX * line, dy: -e.deltaY * line };
}

/** The key held to zoom: ⌘ on a Mac, Ctrl elsewhere. */
export const zoomKey = /Mac|iPhone|iPad/.test(navigator.userAgent) ? "⌘" : "Ctrl";
/** The key held to turn the page area by dragging a corner: Option on a Mac. */
export const turnKey = /Mac|iPhone|iPad/.test(navigator.userAgent) ? "⌥" : "Alt";
