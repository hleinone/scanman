// The application's third-party notices, from what is built:
//   node scripts/notices.mjs
//
// - src/generated/notices.json: every third-party Rust crate the application links (as built
//   for this system: macOS arm64 and x86_64, or Windows x64) and every npm package in its web page, with their licences,
//   listed in About.
// - ../target/notices/THIRD-PARTY-NOTICES.txt, a resource of the bundle that About opens: the
//   licence texts and copyright notices of all of them, and of the parts that aren't crates or
//   packages (Tesseract, Leptonica, the tessdata models, lingua's models, the fonts, Lucide's
//   icons). Each crate's and package's own licence files are used (LICENSE*, LICENCE*,
//   COPYING*, NOTICE*, COPYRIGHT*); only where one ships none is the standard text of its
//   licence used, and the notice says so. Identical texts are printed once.
//
// The output depends only on Cargo.lock, package-lock.json and the files in the repository,
// so it's the same on every run.
import { execFileSync } from "node:child_process";
import { existsSync, mkdirSync, readFileSync, readdirSync, statSync, writeFileSync } from "node:fs";
import { dirname, join } from "node:path";
import { fileURLToPath } from "node:url";

const root = fileURLToPath(new URL("../../", import.meta.url));
const app = join(root, "app");
const here = join(app, "notices");
const cargo = (args) => execFileSync("cargo", args, { cwd: root, maxBuffer: 256 * 1024 * 1024 }).toString();

// MARK: Rust crates

// What the application links, as built for this system (macOS: both of the universal build's
// halves; Windows: x64): the window's crate and its normal
// dependencies, with the features they get there. (`cargo metadata` alone would merge in the
// features that the other crates' tests turn on, and list crates the application doesn't hold.)
const linked = new Map();
const targets = process.platform === "win32"
  ? ["x86_64-pc-windows-msvc"]
  : ["aarch64-apple-darwin", "x86_64-apple-darwin"];
for (const target of targets) {
  const tree = cargo(["tree", "-p", "scanman-tauri", "-e", "normal", "--target", target,
    "--prefix", "none", "--no-dedupe", "-f", "{p}|{l}"]);
  for (const line of tree.split("\n")) {
    const match = /^(\S+) v(\S+)[^|]*\|(.*)$/.exec(line);
    if (!match || match[1].startsWith("scanman-")) continue;
    const [, name, version, license] = match;
    linked.set(`${name}@${version}`, { name, version, license: license.trim() || "see its license file" });
  }
}
const metadata = JSON.parse(cargo(["metadata", "--format-version", "1", "--locked"]));
const byKey = new Map(metadata.packages.map((p) => [`${p.name}@${p.version}`, p]));
const crates = [...linked.values()]
  .sort((a, b) => a.name.localeCompare(b.name) || a.version.localeCompare(b.version, undefined, { numeric: true }));

// MARK: npm packages

// The web page: the production packages, and Svelte, whose runtime is built into it.
const lock = JSON.parse(readFileSync(join(app, "package-lock.json"), "utf8"));
const packages = Object.entries(lock.packages)
  .filter(([path, p]) => path && (!p.dev || /node_modules\/(svelte|esm-env|clsx)$/.test(path)))
  .map(([path, p]) => ({ path, name: path.replace(/^.*node_modules\//, ""), version: p.version, license: p.license ?? "unknown" }))
  .sort((a, b) => a.name.localeCompare(b.name) || a.version.localeCompare(b.version, undefined, { numeric: true }));

mkdirSync(join(app, "src", "generated"), { recursive: true });
writeFileSync(join(app, "src", "generated", "notices.json"), JSON.stringify({
  crates,
  packages: packages.map(({ name, version, license }) => ({ name, version, license })),
}, null, 1) + "\n");

// MARK: Licence texts

/** A crate's or package's own licence files: top-level files (and files in a LICENSES
 * folder) named LICENSE*, LICENCE*, COPYING*, NOTICE*, COPYRIGHT* or UNLICENSE*. */
const LICENCE_NAME = /^(licen[cs]e|copying|notice|copyright|unlicense)s?([-_. ].*)?$/i;
const NOT_TEXT = /\.(html?|rs|js|ts|json|toml|py|sh)$/i;
function licenceFiles(dir) {
  const found = [];
  for (const entry of readdirSync(dir).sort()) {
    const path = join(dir, entry);
    if (!LICENCE_NAME.test(entry)) continue;
    if (statSync(path).isDirectory()) {
      for (const inner of readdirSync(path).sort()) {
        if (statSync(join(path, inner)).isFile() && !NOT_TEXT.test(inner)) found.push(join(path, inner));
      }
    } else if (!NOT_TEXT.test(entry)) {
      found.push(path);
    }
  }
  return found;
}

/** A text as printed: Unix line ends, no trailing spaces, no blank lines around it. */
const clean = (text) => text.replace(/\r\n?/g, "\n").replace(/[ \t]+$/gm, "").replace(/^\n+|\s+$/g, "");
/** Texts that differ only in spacing are the same text. */
const key = (text) => text.replace(/\s+/g, " ").trim();

/** Standard licence texts, for what ships none of its own (notices/spdx/<id>.txt). */
const missing = new Set();
function standardTexts(expression) {
  const ids = expression.replace(/[()]/g, " ").split(/\s+(?:OR|AND|WITH)\s+|\s+|\//)
    .map((id) => id.trim()).filter(Boolean);
  return [...new Set(ids)].map((id) => {
    const path = join(here, "spdx", `${id}.txt`);
    if (!existsSync(path)) missing.add(id);
    return path;
  }).filter(existsSync);
}

const texts = new Map(); // key -> { text, users: Set<string> }
/** One part of the application: its name, where it is from, a copyright line when its
 * licence files carry none, and its licence texts (by number). */
const parts = [];
function addPart({ title, detail, copyright, license, files, standard }) {
  const ids = [];
  for (const file of files) {
    const text = clean(readFileSync(file, "utf8"));
    if (!text) continue;
    const k = key(text);
    if (!texts.has(k)) texts.set(k, { text, users: new Set() });
    texts.get(k).users.add(title);
    ids.push(k);
  }
  parts.push({ title, detail, copyright, license, ids, standard });
}

/** A crate's or package's licence files, or the standard texts of its licence. */
function ownOrStandard(dir, license) {
  const files = dir && existsSync(dir) ? licenceFiles(dir) : [];
  if (files.length) return { files, standard: false };
  return { files: standardTexts(license), standard: true };
}

// Tesseract and Leptonica, built from source and linked statically by tesseract-rs; their
// versions are the ones its build script downloads.
const tesseractRs = metadata.packages.find((p) => p.name === "tesseract-rs");
const tesseractBuild = readFileSync(join(dirname(tesseractRs.manifest_path), "build.rs"), "utf8");
const bundledVersion = (name) => new RegExp(`${name}_VERSION: &str = "([^"]+)"`).exec(tesseractBuild)[1];
const lucide = /`([\s\S]*)`/.exec(readFileSync(join(app, "src", "lib", "lucideLicense.ts"), "utf8"))[1];
const lucideFile = join(root, "target", "notices", "lucide-LICENSE.txt");
mkdirSync(dirname(lucideFile), { recursive: true });
writeFileSync(lucideFile, lucide);
const apache = join(here, "spdx", "Apache-2.0.txt");
const fonts = join(root, "crates", "scanman-export", "fonts");

addPart({
  title: `Tesseract OCR ${bundledVersion("TESSERACT")}`,
  detail: "https://github.com/tesseract-ocr/tesseract (text recognition, linked into the application)",
  copyright: "Copyright © Hewlett-Packard Ltd., Google Inc. and the Tesseract contributors",
  license: "Apache-2.0",
  files: [join(here, "tesseract-LICENSE.txt")],
});
addPart({
  title: `Leptonica ${bundledVersion("LEPTONICA")}`,
  detail: "https://github.com/DanBloomberg/leptonica (image processing for Tesseract, linked into the application)",
  license: "BSD-2-Clause",
  files: [join(here, "leptonica-license.txt")],
});
addPart({
  title: "tessdata_fast 4.1.0",
  detail: "https://github.com/tesseract-ocr/tessdata_fast (osd and script/Latin models, in the application)",
  copyright: "Copyright © Google Inc. and the Tesseract contributors",
  license: "Apache-2.0",
  files: [apache],
});
addPart({
  title: "tessdata_best 4.1.0",
  detail: "https://github.com/tesseract-ocr/tessdata_best (language models, downloaded when a language is added)",
  copyright: "Copyright © Google Inc. and the Tesseract contributors",
  license: "Apache-2.0",
  files: [apache],
});
addPart({
  title: "Lingua language models 1.3.0",
  detail: "https://github.com/pemistahl/lingua-rs (the models of the lingua-<language>-language-model crates, downloaded when a language is added)",
  copyright: "Copyright © 2020-present Peter M. Stahl",
  license: "Apache-2.0",
  files: [join(root, "vendor", "lingua", "LICENSE")],
});
addPart({
  title: "Libertinus Serif",
  detail: "https://github.com/alerque/libertinus (the typeset PDF's font, in the application)",
  license: "OFL-1.1",
  files: [join(fonts, "LICENSE-Libertinus.txt")],
});
addPart({
  title: "DejaVu Sans Mono",
  detail: "https://github.com/dejavu-fonts/dejavu-fonts (the typeset PDF's monospace font, in the application)",
  license: "Bitstream-Vera AND LicenseRef-Arev-Fonts",
  files: [join(fonts, "LICENSE-DejaVu.txt")],
});
const hayroInterpret = metadata.packages.find((p) => p.name === "hayro-interpret");
addPart({
  title: "Foxit fonts",
  detail: "https://pdfium.googlesource.com/pdfium (stand in for fonts an imported PDF doesn't hold, in the application)",
  copyright: "Copyright © 2014 PDFium Authors; original code copyright © 2014 Foxit Software Inc.",
  license: "BSD-3-Clause",
  files: [join(dirname(hayroInterpret.manifest_path), "assets", "LICENSE_FOXIT")],
});
addPart({
  title: "Lucide",
  detail: "https://lucide.dev (icons copied into the application's window)",
  license: "ISC AND MIT",
  files: [lucideFile],
});

for (const c of crates) {
  const meta = byKey.get(`${c.name}@${c.version}`);
  if (!meta) throw new Error(`${c.name} ${c.version} isn't in cargo metadata`);
  const { files, standard } = ownOrStandard(dirname(meta.manifest_path), c.license);
  addPart({
    title: `${c.name} ${c.version}`,
    detail: `Rust crate${meta.repository ? `, ${meta.repository}` : ""}`,
    copyright: standard && meta.authors.length ? `Copyright © ${meta.authors.map((a) => a.replace(/\s*<[^>]*>/, "")).join(", ")}` : undefined,
    license: c.license,
    files,
    standard,
  });
}
for (const p of packages) {
  const dir = join(app, p.path);
  const pkg = JSON.parse(readFileSync(join(dir, "package.json"), "utf8"));
  const author = typeof pkg.author === "string" ? pkg.author : pkg.author?.name;
  const { files, standard } = ownOrStandard(dir, p.license);
  addPart({
    title: `${p.name} ${p.version}`,
    detail: "npm package, in the application's window",
    copyright: standard && author ? `Copyright © ${author.replace(/\s*[<(].*$/, "")}` : undefined,
    license: p.license,
    files,
    standard,
  });
}

// MARK: The file

if (missing.size) throw new Error(`no standard text for ${[...missing].join(", ")}: add notices/spdx/<id>.txt`);

// Texts numbered in the order they're first used.
const numbers = new Map();
for (const part of parts) for (const id of part.ids) if (!numbers.has(id)) numbers.set(id, numbers.size + 1);
const rule = "=".repeat(78);
const out = [
  "Scanman: third-party notices",
  "",
  "Scanman is © 2026 Hannu Leinonen, under the MIT License. It contains the software, models",
  "and fonts listed below. Each part's license texts and notices follow the list; a text that",
  "several parts share is printed once, with all of their names.",
  "",
  "The spelling helper (scanman-spell, GPL-2.0-or-later) and the spelling dictionaries aren't",
  "part of the application: they are downloaded with a language, each with its own license",
  "file.",
  "",
  rule,
  "Parts",
  rule,
  "",
];
for (const part of parts) {
  out.push(part.title, `  ${part.detail}`);
  if (part.copyright) out.push(`  ${part.copyright}`);
  out.push(`  License: ${part.license}`);
  if (part.standard) out.push("  (It ships no license file of its own: the standard text of its license is given.)");
  out.push(`  Texts: ${part.ids.map((id) => `[${numbers.get(id)}]`).join(" ")}`, "");
}
for (const [id, number] of numbers) {
  const { text, users } = texts.get(id);
  out.push(rule, `[${number}] for: ${[...users].join(", ")}`, rule, "", text, "");
}
const file = join(root, "target", "notices", "THIRD-PARTY-NOTICES.txt");
writeFileSync(file, out.join("\n"));
const standard = parts.filter((p) => p.standard).map((p) => p.title);
console.log(`notices: ${crates.length} crates, ${packages.length} packages, ${numbers.size} texts`
  + (standard.length ? `; standard texts for ${standard.join(", ")}` : ""));
