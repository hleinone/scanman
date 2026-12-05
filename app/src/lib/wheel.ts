// What a wheel event over the scan should do: a mouse wheel zooms at the pointer, a trackpad's
// two-finger scroll pans, and a pinch (which arrives as a wheel event with ctrlKey) zooms.
//
// Telling a mouse wheel from a trackpad: browsers don't say which device sent a wheel event, so
// this goes by how the event looks.
// - deltaMode line or page: a notched wheel (Firefox, some Windows mice).
// - WebKit and Chromium also give the legacy `wheelDeltaY`, which is 120 per wheel notch and a
//   small multiple of the pixel delta for a trackpad. A whole multiple of 120 with no sideways
//   movement is a notch.
// - Without `wheelDeltaY`, a whole, sizeable vertical-only pixel delta is taken for a notch.
// A trackpad stream can now and then produce an event that looks like a notch, so for a moment
// after a trackpad-like event everything counts as trackpad: one gesture stays one kind.

export interface WheelInput {
  deltaX: number;
  deltaY: number;
  deltaMode: number;
  ctrlKey: boolean;
  metaKey: boolean;
  wheelDeltaY?: number;
}

export type WheelAction = { kind: "zoom"; factor: number } | { kind: "pan"; dx: number; dy: number };

/** Zoom per wheel notch: about Preview's step. */
export const NOTCH_ZOOM = 1.2;
/** At most this many notches count from one event (a fast spin comes as several at once). */
const MAX_NOTCHES = 4;
/** After a trackpad-like event, this long (ms) of wheel events all count as trackpad. */
const TRACKPAD_HOLD = 250;
/** Without `wheelDeltaY`, a vertical pixel delta at least this big is a notch. */
const NOTCH_PIXELS = 50;

/** Notches turned away from the user (positive: zoom in), or null when not a mouse wheel. */
export function wheelNotches(e: WheelInput): number | null {
  if (e.deltaMode === 1) return -e.deltaY / 3; // lines; three per notch
  if (e.deltaMode === 2) return -e.deltaY; // pages
  if (e.deltaX !== 0 || e.deltaY === 0) return null;
  if (e.wheelDeltaY !== undefined) {
    return e.wheelDeltaY !== 0 && e.wheelDeltaY % 120 === 0 ? e.wheelDeltaY / 120 : null;
  }
  return Number.isInteger(e.deltaY) && Math.abs(e.deltaY) >= NOTCH_PIXELS ? -Math.sign(e.deltaY) : null;
}

export class WheelSorter {
  private trackpadUntil = -Infinity;

  /** What `e`, arriving at `now` (ms), should do. */
  action(e: WheelInput, now: number): WheelAction {
    // A pinch (or ⌘/Ctrl with a wheel): zoom smoothly by the pixel delta.
    if (e.ctrlKey || e.metaKey) {
      if (e.deltaMode !== 0) return { kind: "zoom", factor: notchZoom(wheelNotches(e) ?? 0) };
      return { kind: "zoom", factor: Math.exp(-e.deltaY * 0.01) };
    }
    const notches = now < this.trackpadUntil ? null : wheelNotches(e);
    if (notches !== null) return { kind: "zoom", factor: notchZoom(notches) };
    this.trackpadUntil = now + TRACKPAD_HOLD;
    const line = e.deltaMode === 1 ? 16 : e.deltaMode === 2 ? 400 : 1;
    return { kind: "pan", dx: -e.deltaX * line, dy: -e.deltaY * line };
  }
}

function notchZoom(notches: number): number {
  return NOTCH_ZOOM ** Math.max(-MAX_NOTCHES, Math.min(MAX_NOTCHES, notches));
}
