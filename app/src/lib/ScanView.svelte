<script lang="ts">
  // The page, to pan and zoom: the straightened inside of its area on the scan, as reading
  // sees it, with a mark along each side where the page check found text or ink running into
  // it (the worst issue not dismissed there). "Page Area" shows the whole scan instead, with
  // the area on it to resize and turn (a corner dragged with Option held turns it). An image
  // area's edge moves straight in or out; with Option held it skews the area.
  import { onMount, untrack } from "svelte";
  import Icon from "./Icon.svelte";
  import type { Area, EdgeMarks, PageFit, PageRect, Quad } from "./api";
  import {
    boundingBox, dragged, isBigEnough, partAt, points, pushed, quadAngle, rectQuad, snappedCorner, turned, type Guide, type Part,
  } from "./areaEditing";
  import { drawLayers, pictureScale, type Layer, type Placed } from "./stacking";
  import { t, tip } from "./i18n";
  import { packed } from "./packed";
  import { turnKey, wheelAction, zoomKey } from "./wheel";
  import { holdPointer, releasePointer } from "./dragging";

  let {
    src, alt, edges, rect, dpi = null, fit, detected = null, onrect, onreset, onareaexit, areaEditable = true, stack = [], stackCount = stack.length, onrectall, onresetall,
    areas = null, selectedArea = null, onareaselect, onareachange, onareadraw, onarearemove, onareafit,
    drawing = $bindable(false), drawable = $bindable(false), areaEditing = $bindable(false),
  }: {
    src: string;
    /** The rectangle last found on the scan: Detect Automatically shows it until Done. */
    detected?: PageRect | null;
    /** Esc while the page area has changes not saved: the caller asks whether to keep them. */
    onareaexit?: () => void;
    /** Page Area is being edited (shown by the page bar's Page Area button). */
    areaEditing?: boolean;
    alt: string;
    edges: EdgeMarks | null;
    rect: PageRect;
    /** The scan's resolution, to size the area in millimetres (null: the image doesn't say). */
    dpi?: number | null;
    fit: PageFit;
    onrect: (rect: PageRect) => void;
    onreset: () => void;
    /** Page Area can be opened. */
    areaEditable?: boolean;
    /** The scans of the other pages selected in the list, with their resolutions (null: not
     * said, or not known yet), shown see-through on this one while Page Area of them all is
     * edited (`editTogether`). */
    stack?: { src: string; dpi: number | null; rect: PageRect }[];
    /** How many other pages are selected: more than `stack` when only some of them are drawn. */
    stackCount?: number;
    /** Page Area of several pages done: this area for all of them. */
    onrectall?: (rect: PageRect) => void;
    /** Page Area of several pages reset: each fitted again. */
    onresetall?: () => void;
    /** The page's image areas, to show and edit on it (null: none shown). */
    areas?: Area[] | null;
    selectedArea?: string | null;
    onareaselect?: (id: string | null) => void;
    /** An area's corners moved. */
    onareachange?: (id: string, quad: Quad) => void;
    /** A new area was drawn (null: drawing was cancelled). */
    onareadraw?: (quad: Quad | null) => void;
    onarearemove?: (id: string) => void;
    /** Fit to Photo Corners: false when no photo was found there. */
    onareafit?: (id: string) => Promise<boolean>;
    /** Drawing a new area: the next drag on the page marks it (Add Image Area, in the page's bar). */
    drawing?: boolean;
    /** An area can be drawn now: the page is shown with its areas, not Page Area. */
    drawable?: boolean;
  } = $props();

  // MARK: Image areas

  /** The area being drawn, or an area as it's being dragged (until the change comes back). */
  let drawn = $state<Quad | null>(null);
  let moving = $state<{ id: string; quad: Quad } | null>(null);
  /** What the pointer is over when not dragging: an area and the part of it. */
  let hoverHit = $state<{ id: string; part: Part } | null>(null);
  /** Lines shown while a Shift or ⌥ drag snaps. */
  let guides = $state<Guide[]>([]);
  /** A selected area's corner being turned with ⌥: its index, for the turn cursor. */
  let turningArea = $state<number | null>(null);
  /** An area is being dragged: its toolbar steps aside. */
  let areaDragging = $state(false);
  /** Something that didn't work (Fit to Photo Corners found nothing): said for a moment. */
  let notice = $state<string | null>(null);
  let noticeTimer: ReturnType<typeof setTimeout> | undefined;
  function say(text: string) {
    notice = text;
    clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => (notice = null), 4000);
  }
  async function fitArea(id: string) {
    if ((await onareafit?.(id)) === false) say(t("image-area-fit-none"));
  }

  /** Starts drawing a new area (Add Image Area). */
  export function startDrawing() {
    if (!areas) return;
    drawing = true;
    onareaselect?.(null);
  }

  /** Add Image Area: starts drawing, or stops without an area when drawing. */
  export function toggleDrawing() {
    if (drawing) stopDrawing(null);
    else if (drawable) startDrawing();
  }

  /** Stops drawing without an area (the text cursor left a tag that has none). */
  export function cancelDrawing() {
    drawing = false;
    drawn = null;
  }

  function stopDrawing(quad: Quad | null) {
    drawing = false;
    drawn = null;
    onareadraw?.(quad);
  }

  // The areas came back changed: what was dragged is theirs now.
  $effect(() => { void areas; moving = null; });

  const shownAreas = $derived(
    (areas ?? []).map((a) => (moving && moving.id === a.id ? { ...a, quad: moving.quad } : a)),
  );

  let box: HTMLDivElement;
  let natural = $state({ w: 0, h: 0 });
  let view = $state({ scale: 1, x: 0, y: 0 });
  /** Follows the box's size until the user pans or zooms. */
  let fitMode = $state<"page" | "width" | null>("page");
  let editing = $state(false);

  // MARK: Pan and zoom

  function loaded(e: Event) {
    const img = e.target as HTMLImageElement;
    natural = { w: img.naturalWidth, h: img.naturalHeight };
    gliding = false;
    if (fitMode === "width") fitWidth(); else if (fitMode === "page") fitPage(); else { view = kept(view); applyFollow(); }
  }

  /** The floating bars cover the view's top (the page-area bar, while editing) and bottom
   * (the zoom bar): how far, in screen pixels. */
  let areaBar = $state<HTMLDivElement>();
  let zoomBar = $state<HTMLDivElement>();
  function covered() {
    const top = editing && areaBar ? areaBar.offsetTop + areaBar.offsetHeight : 0;
    const bottom = zoomBar ? box.clientHeight - zoomBar.offsetTop : 0;
    return { top, bottom };
  }

  /** Fits the whole scan between the bars. */
  function fitPage() {
    if (!natural.w) return;
    const { top, bottom } = covered();
    const room = Math.max(box.clientHeight - top - bottom, box.clientHeight * 0.3);
    const s = Math.min(box.clientWidth / content.w, room / content.h) * 0.94;
    const y = top + (room - content.h * s) / 2;
    view = { scale: s, x: (box.clientWidth - content.w * s) / 2, y };
    fitMode = "page";
  }

  function fitWidth() {
    if (!natural.w) return;
    const s = (box.clientWidth * 0.98) / content.w;
    view = { scale: s, x: box.clientWidth * 0.01, y: box.clientWidth * 0.01 };
    fitMode = "width";
    applyFollow();
  }

  // MARK: Following the document text

  /** The place on the page (0 its top, 1 its bottom) to keep at a share of the view's height
   * (`at`), while the document text scrolls; until the user pans or zooms. */
  let following: { y: number; at: number } | null = null;
  /** Moving there smoothly (not while the user pans). */
  let gliding = $state(false);

  /** Keeps place `y` of the page (0 its top, 1 its bottom) at share `at` of the view's height,
   * when the page is taller than the view; `now` false: from when the next page is loaded. */
  export function follow(y: number, at: number, now = true) {
    following = { y, at };
    if (now) applyFollow(true);
  }

  function applyFollow(glide = false) {
    if (!following || !natural.w || !box || editing) return;
    const height = content.h * view.scale;
    const { top, bottom } = covered();
    const room = box.clientHeight - top - bottom;
    if (height <= room) return;
    gliding = glide;
    view = kept({ ...view, y: top + following.at * room - following.y * height });
  }

  /** Room for a handle beyond what a bar covers, in screen pixels. */
  const HANDLE_ROOM = 48;

  /** The view kept so the scan can't be lost: a scan smaller than the view can go anywhere
   * inside it; a larger one can be pulled past each edge far enough to bring its edge (and the
   * page area's handles) clear of the bar on that side. While the page area is edited, it can
   * go as far as half the view, so a handle never feels stuck. */
  function kept(v: { scale: number; x: number; y: number }) {
    if (!natural.w || !box) return v;
    const { top, bottom } = covered();
    const [W, H] = [box.clientWidth, box.clientHeight];
    const loose = (m: number, room: number) => (editing ? Math.max(m, room / 2) : m);
    const axis = (at: number, size: number, room: number, before: number, after: number) => {
      // `before`: how far its leading edge may come in from the view's; `after`: the trailing.
      const lo = Math.min(room - size - loose(after, room), 0);
      const hi = Math.max(loose(before, room), room - size);
      return Math.min(Math.max(at, lo), hi);
    };
    return {
      scale: v.scale,
      x: axis(v.x, content.w * v.scale, W, HANDLE_ROOM, HANDLE_ROOM),
      y: axis(v.y, content.h * v.scale, H, top + HANDLE_ROOM, bottom + HANDLE_ROOM),
    };
  }

  function zoomAt(factor: number, cx: number, cy: number) {
    const s = Math.min(20, Math.max(0.03, view.scale * factor));
    const f = s / view.scale;
    view = kept({ scale: s, x: cx - (cx - view.x) * f, y: cy - (cy - view.y) * f });
    fitMode = null;
    gliding = false;
  }

  function panBy(dx: number, dy: number) {
    view = kept({ ...view, x: view.x + dx, y: view.y + dy });
    fitMode = null;
    following = null;
    gliding = false;
  }

  function local(e: { clientX: number; clientY: number }) {
    const r = box.getBoundingClientRect();
    return { x: e.clientX - r.left, y: e.clientY - r.top };
  }

  // Scrolling pans; with ⌘ (Ctrl elsewhere) held, or a pinch, it zooms at the pointer.
  function wheel(e: WheelEvent) {
    e.preventDefault();
    const p = local(e);
    const legacy = (e as WheelEvent & { wheelDeltaY?: number }).wheelDeltaY;
    const action = wheelAction({ deltaX: e.deltaX, deltaY: e.deltaY, deltaMode: e.deltaMode, ctrlKey: e.ctrlKey,
      metaKey: e.metaKey, wheelDeltaY: legacy });
    if (action.kind === "zoom") zoomAt(action.factor, p.x, p.y);
    else panBy(action.dx, action.dy);
  }

  // WebKit's own pinch events, in case they come instead of ctrl+wheel.
  let gestureStart = 1;
  function gesture(e: Event & { scale?: number; clientX?: number; clientY?: number }) {
    e.preventDefault();
    if (e.type === "gesturestart") { gestureStart = view.scale; return; }
    const p = local({ clientX: e.clientX ?? 0, clientY: e.clientY ?? 0 });
    zoomAt((gestureStart * (e.scale ?? 1)) / view.scale, p.x, p.y);
  }

  // MARK: The page's rectangle, in scan pixels

  type Pt = { x: number; y: number };
  /** Centre, size along its sides and angle, in pixels of the scan. */
  type Box = { cx: number; cy: number; w: number; h: number; angle: number };

  const toBox = (r: PageRect): Box =>
    ({ cx: r.x * natural.w, cy: r.y * natural.h, w: r.width * natural.w, h: r.height * natural.h, angle: r.angle });
  const toRect = (b: Box): PageRect =>
    ({ x: b.cx / natural.w, y: b.cy / natural.h, width: b.w / natural.w, height: b.h / natural.h, angle: b.angle });

  /** The directions of its top side and of its left side downwards. */
  function axes(angle: number): [Pt, Pt] {
    const a = (angle * Math.PI) / 180;
    return [{ x: Math.cos(a), y: Math.sin(a) }, { x: -Math.sin(a), y: Math.cos(a) }];
  }
  const at = (c: Pt, u: Pt, v: Pt, a: number, b: number): Pt => ({ x: c.x + u.x * a + v.x * b, y: c.y + u.y * a + v.y * b });
  const at_ = at;
  const dot = (p: Pt, d: Pt) => p.x * d.x + p.y * d.y;
  const minus = (p: Pt, q: Pt): Pt => ({ x: p.x - q.x, y: p.y - q.y });

  /** Top-left, top-right, bottom-right, bottom-left. */
  function corners(b: Box): Pt[] {
    const [u, v] = axes(b.angle);
    const c = { x: b.cx, y: b.cy };
    return [[-1, -1], [1, -1], [1, 1], [-1, 1]].map(([i, j]) => at(c, u, v, (i * b.w) / 2, (j * b.h) / 2));
  }

  /** Kept inside the scan, at least 5 % of its shorter side (as `PageRect::clamped` does). */
  function inside(b: Box): Box {
    const { w: W, h: H } = natural;
    const min = 0.05 * Math.min(W, H);
    const angle = Math.min(45, Math.max(-45, b.angle));
    const [u, v] = axes(angle);
    const c = { x: Math.min(Math.max(b.cx, 0), W), y: Math.min(Math.max(b.cy, 0), H) };
    // Distances from the centre to the left, right, top and bottom sides.
    const d = [Math.max(b.w / 2, min / 2), Math.max(b.w / 2, min / 2), Math.max(b.h / 2, min / 2), Math.max(b.h / 2, min / 2)];
    for (let round = 0; round < 8; round++) {
      let moved = false;
      for (const [aSide, bSide] of [[0, 2], [1, 2], [1, 3], [0, 3]]) {
        const p = at(c, u, v, aSide === 0 ? -d[0] : d[1], bSide === 2 ? -d[2] : d[3]);
        for (const [out, alongU, alongV] of [[Math.max(-p.x, p.x - W), u.x, v.x], [Math.max(-p.y, p.y - H), u.y, v.y]]) {
          if (out <= 1e-9) continue;
          const side = Math.abs(alongU) >= Math.abs(alongV) ? aSide : bSide;
          const along = Math.max(Math.abs(side === aSide ? alongU : alongV), 1e-9);
          d[side] = Math.max(d[side] - out / along, min / 2);
          moved = true;
        }
      }
      if (!moved) break;
    }
    const centre = at(c, u, v, (d[1] - d[0]) / 2, (d[3] - d[2]) / 2);
    return { cx: centre.x, cy: centre.y, w: d[0] + d[1], h: d[2] + d[3], angle };
  }

  type Size = { w: number; h: number };
  /** Another scan drawn where Done puts this area on it (as the application's `scaled_rect`):
   * at the same size in millimetres when the sizes differ and both say their resolution, else
   * stretched over this one, at the same shares of the scan. */
  function layerSize(layer: { dpi: number | null }, own: Size): Placed | null {
    if (!natural.w) return null;
    const same = own.w === natural.w && own.h === natural.h;
    if (same || !dpi || !layer.dpi) return { w: natural.w, h: natural.h };
    return { w: (own.w * dpi) / layer.dpi, h: (own.h * dpi) / layer.dpi };
  }

  /** Another scan outside Page Area: its own page drawn over this one's, turned upright and
   * stretched to the same size, as the page is shown. */
  function layerOnPage(layer: { rect: PageRect }, own: Size): Placed | null {
    if (!content.w) return null;
    const r = layer.rect;
    const b: Box = { cx: r.x * own.w, cy: r.y * own.h, w: r.width * own.w, h: r.height * own.h, angle: r.angle };
    const c = corners(b)[0];
    const transform = `scale(${content.w / b.w}, ${content.h / b.h}) rotate(${-b.angle}deg) translate(${-c.x}px, ${-c.y}px)`;
    return { w: own.w, h: own.h, transform };
  }

  /** Kept inside the scan by moving it in, its size and angle kept (as `PageRect::moved_inside`
   * does); only what's bigger than the scan is pulled in. */
  function within(b: Box): Box {
    const c = corners(b);
    const xs = c.map((p) => p.x), ys = c.map((p) => p.y);
    const shift = (lo: number, hi: number, side: number) =>
      hi - lo >= side ? side / 2 - (lo + hi) / 2 : Math.max(-lo, 0) - Math.max(hi - side, 0);
    const dx = shift(Math.min(...xs), Math.max(...xs), natural.w), dy = shift(Math.min(...ys), Math.max(...ys), natural.h);
    return inside({ ...b, cx: b.cx + dx, cy: b.cy + dy });
  }

  /** The area when editing started, which Esc goes back to. */
  let before: { rect: PageRect; hand: boolean } | null = null;

  /** Page Area of this page and the others selected (`stack`), their scans on top of each other:
   * nothing is saved until Done, which gives them all the area. */
  let together = $state(false);

  /** Several pages selected: their pages on top of each other (each fitted to this one's), and
   * Page Area is of them all, their whole scans shown as Done places the area. */
  const stacked = $derived(stack.length > 0);
  $effect(() => {
    if (stacked && drawing) untrack(() => stopDrawing(null));
  });

  $effect(() => { areaEditing = editing; });

  /** The page bar's Page Area button: opens Page Area (of all the selected pages when several
   * are), or finishes it as Done does. */
  export function toggleArea() {
    if (editing) finishEditing();
    else if (areaEditable && shown) { if (stack.length) editTogether(); else edit(); }
  }

  /** Opens Page Area (its context menu item). */
  export function edit() {
    together = false;
    setEditing(true);
  }

  /** Opens Page Area of this page and the others selected, shown on top of each other. */
  export function editTogether() {
    if (editing) cancelEditing();
    together = true;
    setEditing(true);
  }

  /** Stops editing and forgets its changes: nothing was saved. */
  export function cancelEditing() {
    together = false;
    pending = null;
    detecting = false;
    setEditing(false);
  }

  /** Stops editing, saving the area (of all the pages, when together) if it changed. */
  export function finishEditing() {
    if (!editing) return;
    const all = together;
    together = false;
    if (detecting) {
      detecting = false;
      if (all) onresetall?.(); else onreset();
    } else if (all) onrectall?.(pending ? toRect(pending) : rect);
    else if (pending && !sameRect(toRect(pending), rect)) onrect(toRect(pending));
    else pending = null;
    setEditing(false);
  }

  /** Changes made in Page Area and not saved yet (Done saves them). */
  export function hasAreaChanges(): boolean {
    return editing && (detecting || (!!pending && !sameRect(toRect(pending), before?.rect ?? rect)));
  }

  const sameRect = (a: PageRect, b: PageRect) =>
    (["x", "y", "width", "height", "angle"] as const).every((k) => Math.abs(a[k] - b[k]) < 1e-6);

  /** Detect Automatically picked: the area found on the scan is shown, and Done goes back to it
   * (each page's own, when together). */
  let detecting = $state(false);
  function detect() {
    pending = within(toBox(detected ?? { x: 0.5, y: 0.5, width: 1, height: 1, angle: 0 }));
    detecting = true;
  }

  /** Changed here and not saved yet (or saved, until the new rectangle comes back). */
  let pending = $state<Box | null>(null);
  $effect(() => {
    void rect;
    if (!untrack(() => editing)) pending = null;
  });
  $effect(() => {
    void src;
    editing = false;
    together = false;
    detecting = false;
    pending = null;
  });

  /** Starts or stops editing the page area; the scan is fitted between the bars, or kept in
   * the tighter limit once editing stops. */
  function setEditing(on: boolean) {
    if (on === editing) return;
    if (on) before = { rect, hand: fit === "hand" };
    // The point in the middle of the view stays there, in the page or on the scan.
    const middle = { x: box.clientWidth / 2, y: box.clientHeight / 2 };
    let at = { x: (middle.x - view.x) / view.scale, y: (middle.y - view.y) / view.scale };
    if (shown) {
      const [u, v] = axes(shown.angle);
      const c0 = corners(shown)[0];
      if (on) at = at_(c0, u, v, at.x, at.y);
      else { const d = minus(at, c0); at = { x: dot(d, u), y: dot(d, v) }; }
    }
    editing = on;
    requestAnimationFrame(() => {
      if (fitMode) refit();
      else view = kept({ scale: view.scale, x: middle.x - at.x * view.scale, y: middle.y - at.y * view.scale });
    });
  }
  const shown = $derived<Box | null>(natural.w ? (pending ?? toBox(rect)) : null);
  const shownCorners = $derived(shown ? corners(shown) : []);
  /** What is shown: the whole scan while the area is edited, else only the page. */
  const pageOnly = $derived(!editing && shown !== null);
  $effect(() => { drawable = pageOnly && !!areas; });
  const content = $derived(pageOnly && shown ? { w: shown.w, h: shown.h } : { w: natural.w, h: natural.h });
  /** The page drawn upright: the scan turned back and moved so the area's top-left corner is
   * at the origin (a scan point P lands at R(−angle)(P − corner)). */
  const pageTransform = $derived(
    pageOnly && shown ? `rotate(${-shown.angle}deg) translate(${-shownCorners[0].x}px, ${-shownCorners[0].y}px)` : "",
  );
  /** The sides marks are drawn along, in what is shown. */
  const drawnCorners = $derived(
    pageOnly ? [{ x: 0, y: 0 }, { x: content.w, y: 0 }, { x: content.w, y: content.h }, { x: 0, y: content.h }] : shownCorners,
  );

  // MARK: Several pages on top of each other

  let picture = $state<HTMLCanvasElement>();
  /** What the picture is drawn from: it's drawn anew only when this changes. */
  const pictureOf = $derived(
    stacked && content.w ? JSON.stringify([src, pageOnly, content.w, content.h, dpi, pageOnly ? rect : null,
      stack.map((l) => [l.src, pageOnly ? l.rect : l.dpi])]) : "",
  );
  /** What was on the picture last: the page and the size it was drawn for. */
  let drawnFor = "";
  $effect(() => {
    const canvas = picture;
    if (!pictureOf || !canvas) { drawnFor = ""; return; }
    return untrack(() => {
      const { w, h } = content;
      const scale = pictureScale(w, h);
      const place = `${src} ${pageOnly} ${w} ${h}`;
      // Of another page or size: what's there goes at once, and the scans show as they come.
      // Else (a page's own area or resolution changed) it's replaced once the new one is done.
      const anew = place !== drawnFor;
      const target = anew ? canvas : document.createElement("canvas");
      target.width = Math.max(1, Math.round(w * scale));
      target.height = Math.max(1, Math.round(h * scale));
      drawnFor = place;
      const own: Layer = { src, place: (size) => ({ ...size, transform: pageTransform }) };
      const others = stack.map((l): Layer => ({ src: l.src, place: (size) => (pageOnly ? layerOnPage(l, size) : layerSize(l, size)) }));
      let stopped = false, done = false;
      // After a moment: the pages' resolutions come one by one, and so do their areas while
      // they're read, each of which would load all the scans again.
      const timer = setTimeout(async () => {
        await drawLayers(target, [own, ...others], scale, () => stopped);
        if (stopped) return;
        if (!anew) canvas.getContext("2d")?.drawImage(target, 0, 0);
        done = true;
      }, anew ? 150 : 1500);
      return () => { stopped = true; clearTimeout(timer); if (anew && !done) drawnFor = ""; };
    });
  });

  // A new or reset area changes what is shown outside Page Area: fit it again.
  $effect(() => {
    void rect;
    void stacked;
    if (!editing) requestAnimationFrame(refit);
  });

  function refit() {
    if (fitMode === "page") fitPage(); else if (fitMode === "width") fitWidth(); else view = kept(view);
  }

  /** The area changed while editing: shown, and saved by Done. */
  function commit(b: Box) {
    pending = b;
    detecting = false;
  }

  // MARK: Dragging

  /** The page is drawn with translate(view) scale(view.scale), so a point in scan pixels is
   * at view + scale * point in the box; this is its exact inverse. */
  function toImage(p: Pt): Pt {
    return { x: (p.x - view.x) / view.scale, y: (p.y - view.y) / view.scale };
  }

  type Grip = "rotate" | "move" | { corner: number } | { side: number };
  // Every move works from where the drag started, so the rectangle stays under the pointer
  // and a turn that pulls it in at the scan's edge springs back when turned back.
  let drag:
    | { kind: "pan"; last: Pt; from: Pt; deselect: boolean }
    | { kind: "draw"; from: Pt }
    | { kind: "area"; id: string; part: Part; from: Pt; start: Quad; moved: boolean }
    | { kind: "rect"; grip: Grip; from: Pt; start: Box; moved: boolean; last: Pt; fine: boolean }
    | null = null;

  function down(e: PointerEvent, grip?: Grip) {
    if (e.button !== 0) return;
    e.stopPropagation();
    // No text selection starts, here or in the text pane.
    e.preventDefault();
    // The cursor of what was grabbed (a page-area handle has its own).
    const grabbed = e.target instanceof Element ? getComputedStyle(e.target).cursor : "";
    heldCursor = grabbed && grabbed !== "auto" && grabbed !== "grab" ? grabbed : "grabbing";
    held = true;
    // Capture on the box, which has the move handler: a handle's events would otherwise reach
    // it twice, once from the handle and once bubbled.
    box.setPointerCapture(e.pointerId);
    const p = local(e);
    // A corner dragged with Option (Alt) held turns the area around its centre.
    const corner = grip && typeof grip === "object" && "corner" in grip ? grip.corner : null;
    if (corner !== null && e.altKey) grip = "rotate";
    rotating = grip === "rotate" ? corner : null;
    if (grip && shown) {
      drag = { kind: "rect", grip, from: toImage(p), start: { ...shown }, moved: false, last: p, fine: e.shiftKey };
      if (!scrolling) { scrolling = true; requestAnimationFrame(edgeScroll); }
      return;
    }
    if (pageOnly && areas) {
      const at = onPage(p);
      if (drawing) { drag = { kind: "draw", from: at }; drawn = rectQuad(at, at); return; }
      const hit = areaAt(at);
      if (hit) {
        if (hit.id !== selectedArea) onareaselect?.(hit.id);
        const start = shownAreas.find((a) => a.id === hit.id)!.quad;
        // Only the selected area's corners and edges move; another is picked up whole.
        const part: Part = hit.id === selectedArea ? hit.part : { kind: "body" };
        drag = { kind: "area", id: hit.id, part, from: at, start, moved: false };
        return;
      }
    }
    // A click outside the selected area lets go of it; a drag pans.
    drag = { kind: "pan", last: p, from: p, deselect: pageOnly && !!areas && !!selectedArea };
  }

  /** A point in the box, as a share of the page. */
  function onPage(p: Pt): Pt {
    const q = toImage(p);
    return { x: q.x / content.w, y: q.y / content.h };
  }

  /** The area at `at` and the part of it: the selected one first (its corners and edges),
   * then any other by its inside. */
  function areaAt(at: Pt): { id: string; part: Part } | null {
    const grab = { w: px(8) / content.w, h: px(8) / content.h };
    const selected = shownAreas.find((a) => a.id === selectedArea);
    const part = selected && partAt(at, selected.quad, grab);
    if (selected && part) return { id: selected.id, part };
    const other = [...shownAreas].reverse().find((a) => partAt(at, a.quad, { w: 0, h: 0 }));
    return other ? { id: other.id, part: { kind: "body" } } : null;
  }

  const partCursor = (part: Part, angle: number) =>
    part.kind === "body" ? "move"
      : part.kind === "corner" ? (turning ? turnCursor(part.index, angle) : cornerCursor(part.index))
      : turning ? skewCursor(part.index, angle) : sideCursor(part.index);

  const size = $derived({ w: content.w || 1, h: content.h || 1 });
  /** The selected area's angle (degrees), for turn cursors. */
  const selectedAngle = $derived.by(() => {
    const a = shownAreas.find((x) => x.id === selectedArea);
    return a ? quadAngle(a.quad, size) : 0;
  });
  /** The selected area's toolbar's size, to keep it inside the view. */
  let floatSize = $state({ w: 0, h: 0 });
  /** Where the selected area's toolbar goes: below it, or above when there's no room. */
  const selectedPlace = $derived.by(() => {
    const a = shownAreas.find((x) => x.id === selectedArea);
    if (!a || !box || !natural.w) return null;
    void view;
    const b = boundingBox(a.quad);
    const centreX = view.x + view.scale * (b.x + b.width / 2) * content.w;
    const top = view.y + view.scale * b.y * content.h;
    const bottom = view.y + view.scale * (b.y + b.height) * content.h;
    // Kept inside the view, a small margin from its edges.
    const half = (floatSize.w || 180) / 2, tall = floatSize.h || 30;
    // Above the zoom bar at the bottom.
    const floor = box.clientHeight - covered().bottom;
    const room = floor - bottom > tall + 16;
    const x = Math.min(Math.max(centreX, half + 8), Math.max(box.clientWidth - half - 8, half + 8));
    const y = room ? bottom + 8 : Math.min(Math.max(top - 8, tall + 8), floor - 8);
    return { x, y, above: !room };
  });
  const hover = $derived(
    !pageOnly || !areas ? ""
      : drawing ? "crosshair"
      : turningArea !== null ? turnCursor(turningArea, selectedAngle)
      : hoverHit ? (hoverHit.id === selectedArea ? partCursor(hoverHit.part, selectedAngle) : "pointer")
      : "",
  );

  function move(e: PointerEvent) {
    turning = e.altKey;
    const p = local(e);
    if (!drag) {
      if (pageOnly && areas) {
        hoverHit = drawing ? null : areaAt(onPage(p));
      }
      return;
    }
    if (drag.kind === "draw") {
      drawn = rectQuad(drag.from, onPage(p));
      return;
    }
    if (drag.kind === "area") {
      const at = onPage(p);
      const part = drag.part;
      let quad: Quad | null;
      guides = [];
      turningArea = part.kind === "corner" && e.altKey ? part.index : null;
      if (part.kind === "corner" && e.altKey) {
        // ⌥: turned around its middle; with Shift, in half degrees and upright within 1°.
        const result = turned(drag.start, drag.from, at, size, e.shiftKey);
        quad = result?.quad ?? null;
        if (result?.guide) guides = [result.guide];
      } else if (part.kind === "corner" && e.shiftKey) {
        // Shift: the corner sticks (within 8 px on screen) to a right angle, level or plumb
        // with a neighbouring corner, and to where two of those meet.
        const corner = points(drag.start)[part.index];
        const result = snappedCorner(drag.start, part.index,
          { x: corner.x + at.x - drag.from.x, y: corner.y + at.y - drag.from.y }, size, px(8));
        quad = result?.quad ?? null;
        if (result) guides = result.guide;
      } else if (part.kind === "edge" && !e.altKey) {
        // An edge moves straight in or out, the area's shape and angles kept.
        quad = pushed(drag.start, part.index, at.x - drag.from.x, at.y - drag.from.y, size);
      } else {
        // A corner moves freely; an edge with ⌥ held skews the area.
        quad = dragged(drag.start, part, at.x - drag.from.x, at.y - drag.from.y);
      }
      drag.moved = true;
      areaDragging = true;
      if (quad) moving = { id: drag.id, quad };
      return;
    }
    if (drag.kind === "pan") {
      panBy(p.x - drag.last.x, p.y - drag.last.y);
      drag.last = p;
      return;
    }
    drag.moved = true;
    drag.last = p;
    drag.fine = e.shiftKey;
    pending = placed(drag.start, drag.grip, drag.from, toImage(p), e.shiftKey);
  }

  /** Near the view's edges (or a bar), a handle being dragged scrolls the scan along. */
  const EDGE = 32;
  let scrolling = false;
  function edgeScroll() {
    if (drag?.kind !== "rect") { scrolling = false; return; }
    const { top, bottom } = covered();
    const p = drag.last;
    const speed = (dist: number) => (dist < EDGE ? (12 * (EDGE - Math.max(dist, 0))) / EDGE : 0);
    const dx = speed(p.x) - speed(box.clientWidth - p.x);
    const dy = speed(p.y - top) - speed(box.clientHeight - bottom - p.y);
    if (dx || dy) {
      const before = { ...view };
      panBy(dx, dy);
      if (view.x !== before.x || view.y !== before.y) {
        drag.moved = true;
        pending = placed(drag.start, drag.grip, drag.from, toImage(p), drag.fine);
      }
    }
    requestAnimationFrame(edgeScroll);
  }

  function up() {
    held = false;
    releasePointer();
    rotating = null;
    turningArea = null;
    areaDragging = false;
    guides = [];
    if (drag?.kind === "rect" && drag.moved && pending) commit(pending);
    if (drag?.kind === "draw") stopDrawing(drawn && isBigEnough(drawn) ? drawn : null);
    // The last shape shown while dragging: always a usable one (an unusable step isn't shown).
    if (drag?.kind === "area" && drag.moved && moving?.id === drag.id && moving.quad !== drag.start) {
      onareachange?.(moving.id, moving.quad);
    }
    if (drag?.kind === "pan" && drag.deselect && Math.hypot(drag.last.x - drag.from.x, drag.last.y - drag.from.y) < 4) {
      onareaselect?.(null);
    }
    drag = null;
  }

  /** `start` dragged and kept inside the scan: moved whole, it stops at the edge; resized or
   * turned, what sticks out is pulled in. */
  const placed = (start: Box, grip: Grip, from: Pt, to: Pt, fine: boolean): Box =>
    grip === "move" ? within(reshaped(start, grip, from, to, fine)) : inside(reshaped(start, grip, from, to, fine));

  /** `start` with grip `grip` dragged from `from` to `to` (scan pixels). */
  function reshaped(start: Box, grip: Grip, from: Pt, to: Pt, fine: boolean): Box {
    const [u, v] = axes(start.angle);
    const c = { x: start.cx, y: start.cy };
    const d = minus(to, from);
    if (grip === "move") return { ...start, cx: start.cx + d.x, cy: start.cy + d.y };
    const min = 0.05 * Math.min(natural.w, natural.h);
    if (grip === "rotate") {
      const a0 = Math.atan2(from.y - c.y, from.x - c.x), a1 = Math.atan2(to.y - c.y, to.x - c.x);
      let angle = start.angle + ((a1 - a0) * 180) / Math.PI;
      angle = ((angle + 540) % 360) - 180;
      // Shift: whole half degrees.
      if (fine) angle = Math.round(angle * 2) / 2;
      return { ...start, angle: Math.min(45, Math.max(-45, angle)) };
    }
    if ("corner" in grip) {
      // The opposite corner stays.
      const sx = grip.corner === 1 || grip.corner === 2 ? 1 : -1;
      const sy = grip.corner >= 2 ? 1 : -1;
      const fixed = at(c, u, v, (-sx * start.w) / 2, (-sy * start.h) / 2);
      const handle = at(c, u, v, (sx * start.w) / 2, (sy * start.h) / 2);
      const p = { x: handle.x + d.x, y: handle.y + d.y };
      const w = Math.max(min, sx * dot(minus(p, fixed), u));
      const h = Math.max(min, sy * dot(minus(p, fixed), v));
      const centre = at(fixed, u, v, (sx * w) / 2, (sy * h) / 2);
      return { ...start, cx: centre.x, cy: centre.y, w, h };
    }
    // A side: the opposite one stays. 0 top, 1 right, 2 bottom, 3 left.
    const along = grip.side === 1 || grip.side === 3 ? u : v;
    const sign = grip.side === 1 || grip.side === 2 ? 1 : -1;
    const half = (grip.side === 1 || grip.side === 3 ? start.w : start.h) / 2;
    const size = Math.max(min, 2 * half + sign * dot(d, along));
    const shift = (sign * (size - 2 * half)) / 2;
    const centre = { x: c.x + along.x * shift, y: c.y + along.y * shift };
    return grip.side === 1 || grip.side === 3
      ? { ...start, cx: centre.x, cy: centre.y, w: size }
      : { ...start, cx: centre.x, cy: centre.y, h: size };
  }

  // MARK: Turning by degrees

  function turnTo(angle: number) {
    if (!shown || !Number.isFinite(angle)) return;
    commit(inside({ ...shown, angle: Math.min(45, Math.max(-45, angle)) }));
  }

  // MARK: Size in millimetres

  /** Common paper sizes, upright (mm). */
  const PAPERS: [string, number, number][] = [
    ["A3", 297, 420], ["A4", 210, 297], ["A5", 148, 210], ["B5", 176, 250], ["Letter", 215.9, 279.4], ["Legal", 215.9, 355.6],
  ];
  const mm = (pixels: number) => (dpi ? (pixels / dpi) * 25.4 : 0);
  const sizeMm = $derived(shown && dpi ? { w: mm(shown.w), h: mm(shown.h) } : null);
  /** The unit the size is shown and typed in (remembered): its millimetres, field step and
   * decimals. */
  const UNITS = { mm: { mm: 1, step: 1, digits: 1 }, cm: { mm: 10, step: 0.1, digits: 2 }, in: { mm: 25.4, step: 0.01, digits: 2 } } as const;
  type Unit = keyof typeof UNITS;
  const storedUnit = localStorage.getItem("scanman.sizeUnit");
  let unit = $state<Unit>(storedUnit && storedUnit in UNITS ? (storedUnit as Unit) : "mm");
  $effect(() => localStorage.setItem("scanman.sizeUnit", unit));
  /** `v` mm in the unit, for a field. */
  const inUnit = (v: number) => (Math.round((v / UNITS[unit].mm) * 10 ** UNITS[unit].digits) / 10 ** UNITS[unit].digits).toString();
  /** A value typed in the unit, in mm. */
  const fromUnit = (v: number) => v * UNITS[unit].mm;
  /** A paper size's sides in the unit, for the menu: "210 × 297 mm". */
  const sizeLabel = (a: number, b: number) => {
    const f = new Intl.NumberFormat(undefined, { maximumFractionDigits: UNITS[unit].digits });
    return `${f.format(a / UNITS[unit].mm)} × ${f.format(b / UNITS[unit].mm)} ${unit}`;
  };
  /** The paper size the area is (within a millimetre), either way round; "" for none. */
  const paper = $derived(
    sizeMm ? (PAPERS.find(([, a, b]) => {
      const [w, h] = sizeMm.w > sizeMm.h ? [b, a] : [a, b];
      return Math.abs(sizeMm.w - w) < 1 && Math.abs(sizeMm.h - h) < 1;
    })?.[0] ?? "") : "",
  );

  /** Sides `width` × `height` mm long, the centre and angle kept, moved in from the edges. */
  function sizeTo(width: number, height: number) {
    if (!shown || !dpi || !(width > 0) || !(height > 0)) return;
    commit(within({ ...shown, w: (width / 25.4) * dpi, h: (height / 25.4) * dpi }));
  }

  /** Custom picked in the size menu: the width and height fields show, whatever the size. */
  let customSize = $state(false);
  $effect(() => { if (!editing) customSize = false; });
  /** The size menu's choice: detected (as found, not changed by hand), a paper size, or custom. */
  const sizeChoice = $derived(detecting ? "auto" : customSize ? "custom" : !pending && fit !== "hand" ? "auto" : paper || "custom");

  /** Picked in the size menu: detect it again, a paper size, or Custom (the fields). */
  function choose(value: string) {
    customSize = value === "custom";
    if (value === "auto") detect();
    else if (value !== "custom") pickPaper(value);
  }

  /** A size typed in the width or height field: the size is Custom from then on. */
  function typeSize(width: number, height: number) {
    customSize = true;
    sizeTo(width, height);
  }

  /** How paper `a` × `b` mm lies on the scan: as the area lies (upright or on its side), else
   * the other way; null when it fits neither way (bigger than the scan). */
  function laid(a: number, b: number): [number, number] | null {
    if (!shown || !dpi) return null;
    const scan = { w: mm(natural.w) + 0.5, h: mm(natural.h) + 0.5 };
    const ways: [number, number][] = shown.w > shown.h ? [[b, a], [a, b]] : [[a, b], [b, a]];
    return ways.find(([w, h]) => w <= scan.w && h <= scan.h) ?? null;
  }

  /** A paper size picked: laid as the area lies, upright or on its side (the other way when
   * only that fits on the scan). */
  function pickPaper(name: string) {
    const found = PAPERS.find(([n]) => n === name);
    const way = found && laid(found[1], found[2]);
    if (way) sizeTo(way[0], way[1]);
  }

  /** Option (Alt) is held: corners turn the area. */
  let turning = $state(false);
  /** A corner is being dragged with Option held: the turn cursor stays wherever the pointer goes. */
  let rotating = $state<number | null>(null);

  /** A drag is on: its cursor holds over the whole window. */
  let held = $state(false);
  let heldCursor = "grabbing";
  const cursor = $derived(rotating !== null && shown ? turnCursor(rotating, shown.angle) : hover);
  $effect(() => { if (held) holdPointer((drag?.kind !== "pan" && cursor) || heldCursor); });
  $effect(() => () => { if (held) releasePointer(); });

  function modifiers(e: KeyboardEvent) {
    turning = e.altKey;
  }

  function key(e: KeyboardEvent) {
    modifiers(e);
    const target = e.target instanceof Element ? e.target : null;
    if (target?.closest("input, textarea, [contenteditable='true'], .cm-editor, .backdrop")) return;
    if (!editing && pageOnly && areas) {
      if (e.key === "Escape" && drawing) { stopDrawing(null); return; }
      if (e.key === "Escape" && selectedArea) { onareaselect?.(null); return; }
      if ((e.key === "Delete" || e.key === "Backspace") && selectedArea) {
        e.preventDefault();
        onarearemove?.(selectedArea);
      }
      return;
    }
    if (!editing || !shown) return;
    if (e.key === "Escape") { if (hasAreaChanges() && onareaexit) onareaexit(); else cancelEditing(); return; }
    if (e.key === "Enter") { e.preventDefault(); finishEditing(); return; }
    // Option (Alt) + ←/→ turns by a tenth of a degree; with Shift, by a whole one.
    if (!e.altKey || (e.key !== "ArrowLeft" && e.key !== "ArrowRight")) return;
    e.preventDefault();
    const step = (e.shiftKey ? 1 : 0.1) * (e.key === "ArrowRight" ? 1 : -1);
    turnTo(Math.round((shown.angle + step) * 100) / 100);
  }

  onMount(() => {
    for (const type of ["gesturestart", "gesturechange"]) box.addEventListener(type, gesture as EventListener);
    const resized = new ResizeObserver(() => {
      if (fitMode === "page") fitPage(); else if (fitMode === "width") fitWidth(); else view = kept(view);
    });
    resized.observe(box);
    return () => resized.disconnect();
  });

  // MARK: Drawing

  // Marks and handles are sized in screen pixels, so they look the same at any zoom.
  const px = (n: number) => n / view.scale;
  const thickness = 6;
  const marks = $derived(
    edges
      ? (["top", "right", "bottom", "left"] as const).flatMap((edge, side) =>
          edges[edge] && edges[edge] !== "ok" ? [{ edge, side, severity: edges[edge]! }] : [])
      : [],
  );
  /** Side `side` (0 top, 1 right, 2 bottom, 3 left) moved `out` pixels outwards. */
  function sideLine(side: number, out: number): [Pt, Pt] {
    const c = drawnCorners;
    const [a, b] = [c[side], c[(side + 1) % 4]];
    const mid = { x: (c[0].x + c[2].x) / 2, y: (c[0].y + c[2].y) / 2 };
    const m = { x: (a.x + b.x) / 2, y: (a.y + b.y) / 2 };
    const n = minus(m, mid);
    const len = Math.hypot(n.x, n.y) || 1;
    const o = { x: (n.x / len) * out, y: (n.y / len) * out };
    return [{ x: a.x + o.x, y: a.y + o.y }, { x: b.x + o.x, y: b.y + o.y }];
  }
  const sideMids = $derived(shownCorners.map((p, i) => {
    const q = shownCorners[(i + 1) % 4];
    return { x: (p.x + q.x) / 2, y: (p.y + q.y) / 2 };
  }));
  const sideCursor = (side: number) => (side % 2 === 0 ? "ns-resize" : "ew-resize");
  const cornerCursor = (corner: number) => (corner % 2 === 0 ? "nwse-resize" : "nesw-resize");
  /** A turn cursor for corner `corner` (0 top-left, clockwise): a quarter-circle arrow round the
   * outside of the corner, pointing both ways, black outlined in white with a soft shadow. Drawn
   * for the top-left corner and turned for the others and by the area's angle, in 15° steps. */
  const turnCursorCache = new Map<number, string>();
  function turnCursor(corner: number, angle: number): string {
    const turn = (((corner * 90 + Math.round(angle / 15) * 15) % 360) + 360) % 360;
    const cached = turnCursorCache.get(turn);
    if (cached) return cached;
    const arc = "M18 8 A10 10 0 0 0 8 18";
    const heads = "M18 3.5 L24 8 L18 12.5 Z M3.5 18 L8 24 L12.5 18 Z";
    const svg = (size: number) =>
      `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 32 32">` +
      `<defs><filter id="s" x="-20%" y="-20%" width="140%" height="140%">` +
      `<feDropShadow dx="0" dy="0.6" stdDeviation="0.7" flood-opacity="0.45"/></filter></defs>` +
      `<g transform="rotate(${turn} 16 16)" stroke-linejoin="round" stroke-linecap="round">` +
      `<g filter="url(#s)"><path d="${arc}" fill="none" stroke="white" stroke-width="5"/>` +
      `<path d="${heads}" fill="white" stroke="white" stroke-width="3"/></g>` +
      `<path d="${arc}" fill="none" stroke="black" stroke-width="2"/>` +
      `<path d="${heads}" fill="black" stroke="black" stroke-width="0.5"/>` +
      `</g></svg>`;
    const url = (size: number) => `url("data:image/svg+xml,${encodeURIComponent(svg(size))}")`;
    const cursor = `-webkit-image-set(${url(32)} 1x, ${url(64)} 2x) 16 16, ${url(32)} 16 16, ${cornerCursor(corner)}`;
    turnCursorCache.set(turn, cursor);
    return cursor;
  }

  /** A skew cursor for edge `edge` (0 top, clockwise): two half arrows along it pointing
   * opposite ways, drawn like the turn cursor and turned by the area's angle in 15° steps. */
  const skewCursorCache = new Map<number, string>();
  function skewCursor(edge: number, angle: number): string {
    const turn = (((edge * 90 + Math.round(angle / 15) * 15) % 360) + 360) % 360;
    const cached = skewCursorCache.get(turn);
    if (cached) return cached;
    const lines = "M6 11 H24 M8 21 H26";
    const heads = "M24 11 L19 6.5 L19 11 Z M8 21 L13 25.5 L13 21 Z";
    const svg = (size: number) =>
      `<svg xmlns="http://www.w3.org/2000/svg" width="${size}" height="${size}" viewBox="0 0 32 32">` +
      `<defs><filter id="s" x="-20%" y="-20%" width="140%" height="140%">` +
      `<feDropShadow dx="0" dy="0.6" stdDeviation="0.7" flood-opacity="0.45"/></filter></defs>` +
      `<g transform="rotate(${turn} 16 16)" stroke-linejoin="round" stroke-linecap="round">` +
      `<g filter="url(#s)"><path d="${lines}" fill="none" stroke="white" stroke-width="5"/>` +
      `<path d="${heads}" fill="white" stroke="white" stroke-width="3"/></g>` +
      `<path d="${lines}" fill="none" stroke="black" stroke-width="2"/>` +
      `<path d="${heads}" fill="black" stroke="black" stroke-width="0.5"/>` +
      `</g></svg>`;
    const url = (size: number) => `url("data:image/svg+xml,${encodeURIComponent(svg(size))}")`;
    const cursor = `-webkit-image-set(${url(32)} 1x, ${url(64)} 2x) 16 16, ${url(32)} 16 16, ${edge % 2 === 0 ? "ew-resize" : "ns-resize"}`;
    skewCursorCache.set(turn, cursor);
    return cursor;
  }

  const angleText = $derived(shown ? (Math.round(shown.angle * 10) / 10).toString() : "0");
</script>

<svelte:window onkeydown={key} onkeyup={modifiers} onblur={() => (turning = false)} />

<div class="scan" style={cursor ? `cursor: ${cursor}` : ""} bind:this={box} onwheel={wheel} onpointerdown={(e) => down(e)} onpointermove={move} onpointerup={up} onpointercancel={up}
  ondblclick={() => (fitMode === "page" ? fitWidth() : fitPage())} role="presentation">
  <div class="page" class:gliding style="transform: translate({view.x}px, {view.y}px) scale({view.scale}); width: {content.w}px; height: {content.h}px">
    <div class="clip">
      <img {src} {alt} onload={loaded} draggable="false"
        style={natural.w ? `width: ${natural.w}px; height: ${natural.h}px; transform: ${pageTransform}` : ""} />
      {#if stacked}
        <!-- This page's scan and the others selected, each weighing the same. -->
        <canvas bind:this={picture} style="width: {content.w}px; height: {content.h}px"></canvas>
      {/if}
    </div>
    {#if shown}
      <svg viewBox="0 0 {content.w} {content.h}" width={content.w} height={content.h} class:editing>
        {#if editing}
          <path class="outside" fill-rule="evenodd"
            d="M0 0H{natural.w}V{natural.h}H0Z M{shownCorners.map((p) => `${p.x} ${p.y}`).join(' L')}Z" />
        {/if}
        {#each stacked ? [] : marks as m (m.edge)}
          {@const [a, b] = sideLine(m.side, px(3 + thickness / 2))}
          <line class="mark {m.severity}" x1={a.x} y1={a.y} x2={b.x} y2={b.y} stroke-width={px(thickness)} />
        {/each}
        {#if pageOnly && areas}
          {#each shownAreas as a (a.id)}
            {@const corners = points(a.quad).map((q) => ({ x: q.x * content.w, y: q.y * content.h }))}
            <polygon class="figure" class:selected={a.id === selectedArea} class:detected={a.source === "detected"}
              points={corners.map((q) => `${q.x},${q.y}`).join(" ")} stroke-width={px(a.id === selectedArea ? 2 : 1.5)} />
            {#if a.id === selectedArea}
              {#each corners as q, i (i)}
                <circle class="handle" cx={q.x} cy={q.y} r={px(6)} stroke-width={px(1.5)} />
              {/each}
            {/if}
          {/each}
          {#each guides as [a, b], i (i)}
            <line class="guide" x1={a.x * content.w} y1={a.y * content.h} x2={b.x * content.w} y2={b.y * content.h}
              stroke-width={px(1)} stroke-dasharray="{px(4)} {px(3)}" />
          {/each}
          {#if drawn}
            <polygon class="figure drawing" points={points(drawn).map((q) => `${q.x * content.w},${q.y * content.h}`).join(" ")}
              stroke-width={px(1.5)} stroke-dasharray="{px(5)} {px(4)}" />
          {/if}
        {/if}
        {#if editing}
          <polygon class="area" points={shownCorners.map((p) => `${p.x},${p.y}`).join(" ")} stroke-width={px(1.5)}
            onpointerdown={(e) => down(e, "move")} role="presentation"><title>{t("page-area-move-hint")}</title></polygon>
          {#each sideMids as p, side}
            <rect class="handle" x={p.x - px(5)} y={p.y - px(5)} width={px(10)} height={px(10)} stroke-width={px(1.5)}
              style="cursor: {sideCursor(side)}" onpointerdown={(e) => down(e, { side })} role="presentation" />
          {/each}
          {#each shownCorners as p, corner}
            <circle class="handle" cx={p.x} cy={p.y} r={px(7)} stroke-width={px(1.5)}
              style="cursor: {(turning || rotating !== null) && shown ? turnCursor(rotating ?? corner, shown.angle) : cornerCursor(corner)}" onpointerdown={(e) => down(e, { corner })}
              role="presentation"><title>{t("page-area-turn-hint", { key: turnKey })}</title></circle>
          {/each}
        {/if}
      </svg>
    {/if}
  </div>

  {#if pageOnly && areas && drawing}
    <div class="area-tools" role="toolbar" tabindex="-1" onpointerdown={(e) => e.stopPropagation()}>
      <span class="hint">{t("image-area-draw-hint")}</span>
      <button onclick={() => stopDrawing(null)}>{t("cancel")}</button>
    </div>
  {:else if pageOnly && areas && selectedPlace && !areaDragging}
    <div class="area-float" role="toolbar" tabindex="-1" style="left: {selectedPlace.x}px; top: {selectedPlace.y}px"
      bind:clientWidth={floatSize.w} bind:clientHeight={floatSize.h}
      class:above={selectedPlace.above} title={t("image-area-selected-hint", { key: turnKey })}
      onpointerdown={(e) => e.stopPropagation()} ondblclick={(e) => e.stopPropagation()}>
      <button class="plain" title={t("image-area-fit-help")} onclick={() => fitArea(selectedArea!)}>{t("image-area-fit")}</button>
      <button class="plain" title={t("image-area-remove-help")} onclick={() => onarearemove?.(selectedArea!)}><Icon name="close" /> {t("image-area-remove")}</button>
    </div>
  {/if}

  {#if editing}
    <div class="area-tools" bind:this={areaBar} role="toolbar" tabindex="-1" onpointerdown={(e) => e.stopPropagation()} ondblclick={(e) => e.stopPropagation()}>
      {#if together}<strong>{t("page-area-together", { count: stackCount + 1 })}</strong>{/if}
      <select class="paper" title={t(dpi ? "page-area-paper-size" : "page-area-no-resolution")} aria-label={t("page-area-paper-size")}
        value={sizeChoice}
        onchange={(e) => { const select = e.currentTarget as HTMLSelectElement; choose(select.value); select.value = sizeChoice; }}>
        <option value="auto" title={t(together ? "page-area-reset-help-many" : "page-area-reset-help")}>{t("page-area-reset")}</option>
        <hr />
        {#each PAPERS as [name, a, b] (name)}<option value={name} disabled={!sizeMm || !laid(a, b)}>{name} ({sizeLabel(a, b)})</option>{/each}
        <option value="custom" disabled={!sizeMm}>{t("page-area-custom")}</option>
      </select>
      <!-- The size, always shown: typing one makes the size Custom. -->
      <span class="size">
        <input type="number" step={UNITS[unit].step} min="0" aria-label={t("page-area-width")} title={t("page-area-width")} value={sizeMm ? inUnit(sizeMm.w) : ""}
          disabled={!sizeMm} onchange={(e) => typeSize(fromUnit(parseFloat((e.currentTarget as HTMLInputElement).value)), sizeMm?.h ?? 0)} />×
        <input type="number" step={UNITS[unit].step} min="0" aria-label={t("page-area-height")} title={t("page-area-height")} value={sizeMm ? inUnit(sizeMm.h) : ""}
          disabled={!sizeMm} onchange={(e) => typeSize(sizeMm?.w ?? 0, fromUnit(parseFloat((e.currentTarget as HTMLInputElement).value)))} />
        <select class="unit" aria-label={t("page-area-unit")} title={t("page-area-unit")} bind:value={unit}>
          {#each Object.keys(UNITS) as u (u)}<option value={u}>{u}</option>{/each}
        </select>
      </span>
      <label class="angle" title={t("page-area-angle-help", { key: turnKey })}>
        {t("page-area-angle")}
        <input type="number" step="0.1" min="-45" max="45" value={angleText}
          onchange={(e) => turnTo(parseFloat((e.currentTarget as HTMLInputElement).value))} />°
      </label>
      <button class="cancel" title={t("page-area-cancel-help")} onclick={cancelEditing}>{t("cancel")}</button>
      <button class="primary done" title={t("page-area-done-help")} onclick={finishEditing}>{t("page-area-done")}</button>
    </div>
  {/if}

  {#if notice}
    <div class="notice" role="status">{notice}</div>
  {/if}

  <div class="tools" bind:this={zoomBar} use:packed={true} role="toolbar" tabindex="-1" onpointerdown={(e) => e.stopPropagation()} ondblclick={(e) => e.stopPropagation()}>
    <button class="plain packs" class:on={fitMode === "page"} title={t("fit-page")} aria-label={t("fit-page")} onclick={fitPage}>
      <span class="ic"><Icon name="fitPage" /></span><span class="label">{t("fit-page")}</span></button>
    <button class="plain packs" class:on={fitMode === "width"} title={t("fit-width")} aria-label={t("fit-width")} onclick={fitWidth}>
      <span class="ic"><Icon name="fitWidth" /></span><span class="label">{t("fit-width")}</span></button>
    <span title={t("scan-view-help", { key: zoomKey })}>{Math.round(view.scale * 100)} %</span>
  </div>
</div>

<style>
  .scan { position: absolute; inset: 0; overflow: hidden; background: var(--canvas); cursor: grab; touch-action: none; }
  .scan:active { cursor: grabbing; }
  .page { position: absolute; left: 0; top: 0; transform-origin: 0 0; box-shadow: 0 2px 14px rgba(0, 0, 0, 0.45); background: white; }
  .page.gliding { transition: transform 0.18s ease-out; }
  img, svg, canvas { position: absolute; left: 0; top: 0; display: block; }
  img { transform-origin: 0 0; max-width: none; }
  .clip { position: absolute; inset: 0; overflow: hidden; }
  svg { overflow: visible; pointer-events: none; }
  svg.editing .handle { pointer-events: all; }
  .outside { fill: rgba(40, 40, 46, 0.38); }
  svg.editing .outside { fill: rgba(40, 40, 46, 0.5); }
  .area { fill: rgba(31, 111, 214, 0.06); stroke: var(--accent); }
  .figure { fill: rgba(31, 111, 214, 0.08); stroke: var(--accent); }
  .figure.detected { stroke-dasharray: none; fill: rgba(31, 111, 214, 0.05); }
  .figure.selected { fill: rgba(31, 111, 214, 0.14); }
  .figure.drawing { fill: rgba(31, 111, 214, 0.1); }
  .guide { stroke: var(--accent); fill: none; pointer-events: none; }
  .area-float { position: absolute; display: flex; gap: 2px; align-items: center; transform: translateX(-50%);
    background: var(--float-bg); color: var(--text); border-radius: 7px; box-shadow: 0 1px 4px rgba(0, 0, 0, 0.2); padding: 2px;
    white-space: nowrap; cursor: default; }
  .area-float.above { transform: translate(-50%, -100%); }
  .notice { position: absolute; left: 50%; top: 10px; transform: translateX(-50%); max-width: min(320px, calc(100% - 20px));
    background: var(--float-bg); color: var(--text); border-radius: 7px; box-shadow: 0 1px 4px rgba(0, 0, 0, 0.2); padding: 6px 10px;
    color: var(--warning); line-height: 1.35; pointer-events: none; }
  svg.editing .area { pointer-events: all; cursor: move; }
  .handle { fill: white; stroke: var(--accent); }
  .mark { stroke-linecap: round; }
  .mark.warning { stroke: var(--warning); }
  .mark.error { stroke: var(--error); }
  .tools, .area-tools { position: absolute; display: flex; gap: 2px; align-items: center; background: var(--float-bg); color: var(--text);
    border-radius: 7px; box-shadow: 0 1px 4px rgba(0, 0, 0, 0.2); cursor: default; }
  .tools { left: 10px; bottom: 10px; padding: 3px 3px 3px 3px; white-space: nowrap; }
  .area-tools { left: 10px; right: 10px; top: 10px; padding: 4px 4px 4px 10px; gap: 4px 8px; flex-wrap: wrap; }
  .tools > span { margin-left: 6px; color: var(--muted); font-variant-numeric: tabular-nums; }
  /* A narrow scan (packed.ts): the zoom bar's buttons keep their icons, their names in the
     tooltips. */
  .tools .ic { display: none; }
  .tools:global(.compact) .ic { display: inline; }
  .tools:global(.compact) .label { display: none; }
  /* Down to their icons: the icon buttons' size and look. */
  .tools:global(.compact) .packs { box-sizing: border-box; width: 26px; height: 26px; padding: 0; display: inline-flex;
    align-items: center; justify-content: center; background: var(--surface); border: 1px solid var(--line); }
  .tools:global(.compact) .packs:hover:not(:disabled) { background: var(--surface-hover); }
  .tools:global(.compact) .packs.on { background: var(--accent-soft); border-color: var(--accent); }
  .tools:global(.compact) .packs :global(svg) { display: block; width: 16px; height: 16px; }
  .tools > span:last-child { margin-right: 6px; }
  .tools .on { color: var(--accent-text); font-weight: 600; }
  .hint { color: var(--muted); }
  .hint { font-size: 0.92em; }
  .area-tools .cancel { margin-left: auto; }
  .area-tools .done { padding: 3px 10px; }
  .size { display: flex; align-items: center; gap: 4px; white-space: nowrap; color: var(--muted); }
  .unit { font: inherit; }
  .size input { width: 64px; font: inherit; padding: 2px 4px; border: 1px solid var(--line); border-radius: 5px; text-align: right; }
  .angle { display: flex; align-items: center; gap: 4px; white-space: nowrap; color: var(--muted); }
  .paper { font: inherit; }
  .angle input { width: 52px; font: inherit; padding: 2px 4px; border: 1px solid var(--line); border-radius: 5px; text-align: right; }
</style>
