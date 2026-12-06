// The UI's languages as reactive state: whatever shows text from `t` follows when they
// change (Settings > Application language), without a restart.

export const ui = $state({
  /** The supported languages in the order they're tried, English last. */
  locales: ["en"] as string[],
});
