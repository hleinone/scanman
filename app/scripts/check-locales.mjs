// Checks that every translation parses and has the same messages and variables as English.
//   node scripts/check-locales.mjs
import { readFileSync, readdirSync } from "node:fs";
import { FluentResource } from "@fluent/bundle";

const dir = new URL("../../locales/", import.meta.url);

/** Message id → the variables it uses, from Fluent's own parse. */
function parse(file) {
  const resource = new FluentResource(readFileSync(new URL(file, dir), "utf8"));
  const ids = new Map();
  for (const message of resource.body) {
    const vars = new Set();
    JSON.stringify(message.value, (key, value) => {
      if (value && value.type === "var") vars.add(value.name);
      return value;
    });
    ids.set(message.id, vars);
  }
  return ids;
}

const english = parse("en.ftl");
let failed = false;
const fail = (text) => {
  console.error(text);
  failed = true;
};
for (const file of readdirSync(dir).filter((f) => f.endsWith(".ftl") && f !== "en.ftl")) {
  const other = parse(file);
  for (const [id, vars] of english) {
    const theirs = other.get(id);
    if (!theirs) fail(`${file}: missing ${id}`);
    else for (const v of vars) if (!theirs.has(v)) fail(`${file}: ${id} doesn't use $${v}`);
  }
  for (const id of other.keys()) if (!english.has(id)) fail(`${file}: ${id} isn't in en.ftl`);
}
console.log(failed ? "locales differ" : `locales match (${english.size} messages)`);
process.exit(failed ? 1 : 0);
