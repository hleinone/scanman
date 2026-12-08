// Writes src/generated/notices.json: every third-party Rust crate in the application (as
// built for macOS) and every npm package in its web page, with their licences, for About.
//   node scripts/notices.mjs
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";

const root = new URL("../../", import.meta.url);
// What the application links, as built for macOS: the window's crate and its normal
// dependencies, with the features they get there. (`cargo metadata` would merge in the
// features that the other crates' tests turn on, and list crates the application doesn't hold.)
const tree = execFileSync("cargo",
  ["tree", "-p", "scanman-tauri", "-e", "normal", "--target", "aarch64-apple-darwin",
    "--prefix", "none", "--no-dedupe", "-f", "{p}|{l}"],
  { cwd: root, maxBuffer: 64 * 1024 * 1024 }).toString();
const seen = new Map();
for (const line of tree.split("\n")) {
  const match = /^(\S+) v(\S+)[^|]*\|(.*)$/.exec(line);
  if (!match || match[1].startsWith("scanman-")) continue;
  const [, name, version, license] = match;
  seen.set(`${name}@${version}`, { name, version, license: license.trim() || "see its licence file" });
}
const crates = [...seen.values()]
  .sort((a, b) => a.name.localeCompare(b.name) || a.version.localeCompare(b.version));

// The web page: the production packages, and Svelte, whose runtime is built into it.
const lock = JSON.parse(readFileSync(new URL("package-lock.json", new URL("app/", root)), "utf8"));
const packages = Object.entries(lock.packages)
  .filter(([path, p]) => path && (!p.dev || /node_modules\/(svelte|esm-env|clsx)$/.test(path)))
  .map(([path, p]) => ({ name: path.replace(/^.*node_modules\//, ""), version: p.version, license: p.license ?? "unknown" }))
  .sort((a, b) => a.name.localeCompare(b.name));

writeFileSync(new URL("app/src/generated/notices.json", root), JSON.stringify({ crates, packages }, null, 1) + "\n");
console.log(`notices: ${crates.length} crates, ${packages.length} packages`);
