// Checks that every translation parses and has the same messages as English, each using the
// same variables: none missing, none English doesn't give.
//   node scripts/check-locales.mjs
import { readFileSync, readdirSync } from "node:fs";
import { FluentResource } from "@fluent/bundle";

const dir = new URL("../../locales/", import.meta.url);

let failed = false;
const fail = (text) => {
  console.error(text);
  failed = true;
};

/** Message id → the variables it uses, from Fluent's own parse. */
function parse(file) {
  const text = readFileSync(new URL(file, dir), "utf8");
  const resource = new FluentResource(text);
  // The parser skips what it can't read: every message line has to come through.
  const written = text.match(/^-?[a-zA-Z][\w-]* *=/gm)?.length ?? 0;
  if (written !== resource.body.length) fail(`${file}: ${written - resource.body.length} messages couldn't be read`);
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
for (const file of readdirSync(dir).filter((f) => f.endsWith(".ftl") && f !== "en.ftl")) {
  const other = parse(file);
  for (const [id, vars] of english) {
    const theirs = other.get(id);
    if (!theirs) fail(`${file}: missing ${id}`);
    else {
      for (const v of vars) if (!theirs.has(v)) fail(`${file}: ${id} doesn't use $${v}`);
      for (const v of theirs) if (!vars.has(v)) fail(`${file}: ${id} uses $${v}, which en.ftl doesn't give`);
    }
  }
  for (const id of other.keys()) if (!english.has(id)) fail(`${file}: ${id} isn't in en.ftl`);
}

// Windows' own words (windows/<language>.ftl) replace messages of the same language's file, so
// each one must be there, with the same variables.
const windowsDir = new URL("windows/", dir);
let overrides = 0;
for (const file of readdirSync(windowsDir).filter((f) => f.endsWith(".ftl"))) {
  const base = parse(file);
  for (const [id, vars] of parse(`windows/${file}`)) {
    overrides++;
    const theirs = base.get(id);
    if (!theirs) fail(`windows/${file}: ${id} isn't in ${file}`);
    else if ([...vars].sort().join() !== [...theirs].sort().join()) fail(`windows/${file}: ${id}'s variables differ from ${file}'s`);
  }
}
for (const file of readdirSync(dir).filter((f) => f.endsWith(".ftl"))) {
  if (!readdirSync(windowsDir).includes(file)) fail(`windows/${file} is missing`);
}
console.log(failed ? "locales differ" : `locales match (${english.size} messages, ${overrides} Windows words)`);
process.exit(failed ? 1 : 0);
