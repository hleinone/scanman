// Writes src/generated/notices.json: every third-party Rust crate in the application (as
// built for macOS) and every npm package in its web page, with their licences, for About.
//   node scripts/notices.mjs
import { execFileSync } from "node:child_process";
import { readFileSync, writeFileSync } from "node:fs";

const root = new URL("../../", import.meta.url);
const metadata = JSON.parse(execFileSync("cargo",
  ["metadata", "--format-version", "1", "--filter-platform", "aarch64-apple-darwin"],
  { cwd: root, maxBuffer: 64 * 1024 * 1024 }).toString());

const byId = new Map(metadata.packages.map((p) => [p.id, p]));
const nodes = new Map(metadata.resolve.nodes.map((n) => [n.id, n]));
const start = metadata.packages.find((p) => p.name === "scanman-tauri").id;
// What the application links: normal dependencies only, from the window's crate down.
const seen = new Set([start]);
const queue = [start];
while (queue.length) {
  for (const dep of nodes.get(queue.shift()).deps) {
    if (!dep.dep_kinds.some((k) => k.kind === null) || seen.has(dep.pkg)) continue;
    seen.add(dep.pkg);
    queue.push(dep.pkg);
  }
}
const crates = [...seen].map((id) => byId.get(id))
  .filter((p) => !p.name.startsWith("scanman-"))
  .map((p) => ({ name: p.name, version: p.version, license: p.license ?? (p.license_file ? "see its licence file" : "unknown") }))
  .sort((a, b) => a.name.localeCompare(b.name) || a.version.localeCompare(b.version));

// The web page: the production packages, and Svelte, whose runtime is built into it.
const lock = JSON.parse(readFileSync(new URL("package-lock.json", new URL("app/", root)), "utf8"));
const packages = Object.entries(lock.packages)
  .filter(([path, p]) => path && (!p.dev || /node_modules\/(svelte|esm-env|clsx)$/.test(path)))
  .map(([path, p]) => ({ name: path.replace(/^.*node_modules\//, ""), version: p.version, license: p.license ?? "unknown" }))
  .sort((a, b) => a.name.localeCompare(b.name));

writeFileSync(new URL("app/src/generated/notices.json", root), JSON.stringify({ crates, packages }, null, 1) + "\n");
console.log(`notices: ${crates.length} crates, ${packages.length} packages`);
