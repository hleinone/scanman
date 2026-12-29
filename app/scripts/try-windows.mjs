// Tries out Scanman on Windows as people use it: installs it, opens Scanman documents
// (.scanman) as File Explorer does, and uses its window, for what the tests of the code can't
// tell: the installer's file association, the files opened reaching the window, the pickers.
//
//     node scripts/try-windows.mjs INSTALLER.exe SCREENSHOTS_FOLDER
//     node scripts/try-windows.mjs OLDER_INSTALLER.exe SCREENSHOTS_FOLDER VERSION
//
// With VERSION, the newest one released, it installs the older one and updates it to that from
// inside Scanman instead.
//
// For a machine of its own (GitHub's): it installs Scanman and works in Documents\Scanman,
// which must not be there yet. The window is a web view, driven through its debugging port.

import { execFileSync, spawn } from "node:child_process";
import { randomUUID } from "node:crypto";
import fs from "node:fs";
import os from "node:os";
import path from "node:path";
import { crc32, deflateSync } from "node:zlib";

const [installer, shots, version] = process.argv.slice(2);
const PORT = 9222;
const wait = (ms) => new Promise((r) => setTimeout(r, ms));
const powershell = (command) =>
  execFileSync("powershell", ["-NoProfile", "-Command", `$ErrorActionPreference = "Stop"; ${command}`], { encoding: "utf8" }).trim();

/** Has Scanman's web view open its debugging port. By the machine's policy: the variable
 * WEBVIEW2_ADDITIONAL_BROWSER_ARGUMENTS isn't heeded for administrators, as GitHub's user is. */
const openPort = () => execFileSync("reg", ["add", "HKLM\\SOFTWARE\\Policies\\Microsoft\\Edge\\WebView2\\AdditionalBrowserArguments",
  "/v", "scanman.exe", "/t", "REG_SZ", "/d", `--remote-debugging-port=${PORT}`, "/f"], { stdio: "ignore" });

function check(what, ok, detail = "") {
  if (!ok) throw new Error(`${what}${detail ? `: ${detail}` : ""}`);
  console.log(`✓ ${what}`);
}

/** Asks `ask` until it gives something, for up to `seconds`. */
async function until(what, ask, seconds = 30) {
  const start = Date.now();
  let last = "";
  while (Date.now() - start < seconds * 1000) {
    try {
      const got = await ask();
      if (got) {
        console.log(`✓ ${what} (${((Date.now() - start) / 1000).toFixed(1)} s)`);
        return got;
      }
    } catch (e) { last = e.message; }
    await wait(250);
  }
  throw new Error(`Not within ${seconds} s: ${what}. ${last}`);
}

// MARK: Documents

function png(width, height, dark) {
  const chunk = (type, data) => {
    const body = Buffer.concat([Buffer.from(type), data]);
    const out = Buffer.alloc(body.length + 8);
    out.writeUInt32BE(data.length, 0);
    body.copy(out, 4);
    out.writeUInt32BE(crc32(body), body.length + 4);
    return out;
  };
  const header = Buffer.alloc(13);
  header.writeUInt32BE(width, 0);
  header.writeUInt32BE(height, 4);
  header.set([8, 0, 0, 0, 0], 8);
  const rows = Buffer.alloc((width + 1) * height, 255);
  for (let y = 0; y < height; y++) {
    rows[y * (width + 1)] = 0;
    if (y > dark && y < dark + 60) rows.fill(0, y * (width + 1) + 200, y * (width + 1) + 500);
  }
  return Buffer.concat([Buffer.from([137, 80, 78, 71, 13, 10, 26, 10]), chunk("IHDR", header), chunk("IDAT", deflateSync(rows)), chunk("IEND", Buffer.alloc(0))]);
}

/** A ZIP with nothing compressed, as Scanman writes its documents. */
function zip(entries) {
  const files = [], directory = [];
  let at = 0;
  for (const [name, data] of entries) {
    const n = Buffer.from(name);
    const common = Buffer.alloc(26);
    common.writeUInt16LE(20, 0);
    common.writeUInt16LE(0x21, 8);
    common.writeUInt32LE(crc32(data), 10);
    common.writeUInt32LE(data.length, 14);
    common.writeUInt32LE(data.length, 18);
    common.writeUInt16LE(n.length, 22);
    const place = Buffer.alloc(14);
    place.writeUInt32LE(at, 10);
    files.push(Buffer.from("PK\x03\x04"), common, n, data);
    directory.push(Buffer.from("PK\x01\x02"), Buffer.from([20, 0]), common, place, n);
    at += 30 + n.length + data.length;
  }
  const d = Buffer.concat(directory);
  const end = Buffer.alloc(18);
  end.writeUInt16LE(entries.length, 4);
  end.writeUInt16LE(entries.length, 6);
  end.writeUInt32LE(d.length, 8);
  end.writeUInt32LE(at, 12);
  return Buffer.concat([...files, d, Buffer.from("PK\x05\x06"), end]);
}

function newDocument(name) {
  const now = new Date().toISOString();
  const pages = [300, 700].map((dark, i) => {
    const id = randomUUID();
    return { page: { id, fileName: `${id}.png`, addedAt: now, editedText: `Page ${i + 1} of ${name}` }, image: png(1000, 1400, dark) };
  });
  const manifest = { formatVersion: 2, id: randomUUID(), name, createdAt: now, textLanguage: "en", pages: pages.map((p) => p.page) };
  return { manifest, images: pages.map((p) => p.image) };
}

function writeDocument({ manifest, images }, file, changed = new Date()) {
  fs.writeFileSync(file, zip([
    ["scanman.json", Buffer.from(JSON.stringify(manifest))],
    ["about.json", Buffer.from(JSON.stringify({ changed: changed.toISOString() }))],
    ...images.map((image, i) => [`pages/${manifest.pages[i].fileName}`, image]),
  ]));
  return file;
}

// MARK: The window

/** Opens `file` as double-clicking it does. */
const open = (file) => spawn("cmd", ["/c", "start", '""', `"${file}"`], { windowsVerbatimArguments: true, stdio: "ignore" });

const running = () => powershell("@(Get-Process scanman -ErrorAction SilentlyContinue).Count") * 1;

let socket = null;
let calls = 0;
const pending = new Map();

async function connect() {
  const target = await until("the window answers", async () =>
    (await (await fetch(`http://127.0.0.1:${PORT}/json`)).json()).find((t) => t.type === "page" && !t.url.startsWith("about:")), 120);
  socket = new WebSocket(target.webSocketDebuggerUrl);
  await new Promise((resolve, reject) => { socket.onopen = resolve; socket.onerror = () => reject(new Error("no connection")); });
  socket.onmessage = ({ data }) => {
    const m = JSON.parse(data);
    pending.get(m.id)?.(m);
    pending.delete(m.id);
  };
}

function call(method, params = {}) {
  const id = ++calls;
  return new Promise((resolve, reject) => {
    const late = setTimeout(() => reject(new Error(`${method}: no answer`)), 20_000);
    pending.set(id, (m) => { clearTimeout(late); if (m.error) reject(new Error(m.error.message)); else resolve(m.result); });
    socket.send(JSON.stringify({ id, method, params }));
  });
}

async function page(expression) {
  const r = await call("Runtime.evaluate", { expression, awaitPromise: true, returnByValue: true });
  if (r.exceptionDetails) throw new Error(r.exceptionDetails.exception?.description ?? r.exceptionDetails.text);
  return r.result.value;
}

let shot = 0;
async function screenshot(name) {
  try {
    const { data } = await call("Page.captureScreenshot");
    fs.writeFileSync(path.join(shots, `${String(++shot).padStart(2, "0")}-${name}.png`), Buffer.from(data, "base64"));
  } catch (e) { console.log(`(no screenshot of ${name}: ${e.message})`); }
}

/** The whole screen, for the system's own windows. */
function screen(name) {
  const file = path.resolve(shots, `${String(++shot).padStart(2, "0")}-${name}.png`);
  try {
    powershell(`Add-Type -AssemblyName System.Windows.Forms, System.Drawing; $b = [Windows.Forms.Screen]::PrimaryScreen.Bounds; $i = New-Object Drawing.Bitmap $b.Width, $b.Height; [Drawing.Graphics]::FromImage($i).CopyFromScreen($b.Location, [Drawing.Point]::Empty, $b.Size); $i.Save('${file}')`);
  } catch (e) { console.log(`(no picture of the screen: ${e.message})`); }
}

const sheet = () => page(`document.querySelector('[role="dialog"]')?.innerText ?? ""`);
const names = () => page(`[...document.querySelectorAll("aside nav .set .name")].map((n) => n.textContent)`);
const selected = () => page(`document.querySelector("aside nav .set.selected .name")?.textContent ?? ""`);

/** Clicks the button that says (or is named) `words`, in the sheet if one is open. */
async function click(words) {
  await until(`click ${words}`, () => page(`(() => {
    const root = document.querySelector('[role="dialog"]') ?? document;
    const b = [...root.querySelectorAll("button")].find((b) => !b.disabled && (b.getAttribute("aria-label") ?? b.innerText).trim().startsWith(${JSON.stringify(words)}));
    b?.click();
    return !!b;
  })()`), 15);
}

/** The items selected in Explorer's windows. */
const shownInExplorer = () => powershell("[Console]::OutputEncoding = [Text.Encoding]::UTF8; (New-Object -ComObject Shell.Application).Windows() | ForEach-Object { $_.Document.SelectedItems() | ForEach-Object Path }").split(/\r?\n/);
const closeExplorer = () => powershell("@((New-Object -ComObject Shell.Application).Windows()) | ForEach-Object { $_.Quit() }");

async function quit() {
  socket?.close();
  execFileSync("taskkill", ["/F", "/T", "/IM", "scanman.exe"], { stdio: "ignore" });
  await until("Scanman has ended", () => running() === 0);
  await wait(1000);
}

// MARK: Trying it out

const library = path.join(powershell("[Environment]::GetFolderPath('MyDocuments')"), "Scanman");
const manifestOf = (name) => JSON.parse(fs.readFileSync(path.join(library, name, "scanman.json"), "utf8"));
const inLibrary = (name) => fs.existsSync(path.join(library, name, "scanman.json"));
const work = fs.mkdtempSync(path.join(os.tmpdir(), "scanman try "));

async function main() {
  fs.mkdirSync(shots, { recursive: true });
  check("the library isn't there yet", !fs.existsSync(library), library);
  openPort();
  execFileSync(installer, ["/S"], { stdio: "inherit" });
  const kind = powershell("(Get-ItemProperty 'Registry::HKEY_CLASSES_ROOT\\.scanman').'(default)'");
  const command = powershell(`(Get-ItemProperty 'Registry::HKEY_CLASSES_ROOT\\${kind}\\shell\\open\\command').'(default)'`);
  check("the installer has .scanman files open in Scanman", /scanman\.exe/i.test(command) && command.includes('"%1"'), command);

  console.log("\nA file double-clicked on a computer new to Scanman");
  const letters = newDocument("Äidin kirjeet 1950–60");
  open(writeDocument(letters, path.join(work, "Äidin kirjeet 1950–60.scanman")));
  await until("Scanman starts", () => running() > 0, 120);
  await connect();
  await until("it offers the language packs first", async () => (await sheet()).includes("English"), 60);
  await screenshot("languages");
  await click("Download");
  await until("English is downloaded", async () => (await sheet()).includes("Downloaded"), 180);
  await click("Close");
  await until("the document is in the library", () => inLibrary(letters.manifest.name));
  await until("and is shown", async () => (await selected()) === letters.manifest.name);
  letters.images.forEach((image, i) =>
    check(`page ${i + 1}'s image is whole`, image.equals(fs.readFileSync(path.join(library, letters.manifest.name, "pages", letters.manifest.pages[i].fileName)))));
  await until("its pages' images are shown", () => page(`[...document.querySelectorAll(".pages img")].filter((i) => i.naturalWidth > 0).length === 2`));
  await screenshot("imported");

  console.log("\nAnother one double-clicked while Scanman is open");
  const maps = newDocument("Maps");
  open(writeDocument(maps, path.join(work, "maps.scanman")));
  await until("it's in the library", () => inLibrary("Maps"));
  await until("and is shown", async () => (await selected()) === "Maps");
  check("one Scanman is running", running() === 1, `${running()}`);

  console.log("\nThe same document back, edited by someone else");
  const edited = structuredClone(maps.manifest);
  edited.pages[0].editedText = "Edited elsewhere";
  const back = writeDocument({ manifest: edited, images: maps.images }, path.join(work, "maps back.scanman"), new Date(Date.now() + 3_600_000));
  open(back);
  await until("Scanman asks", async () => (await sheet()).includes("is already in your library"));
  const asked = await sheet();
  check("with both dates", asked.includes("In your library: changed") && asked.includes("In the file: changed"), asked);
  check("and in Windows' words", asked.includes("Recycle Bin"), asked);
  await screenshot("already-there");
  await click("Keep Both");
  await until("both are kept", async () => (await names()).length === 3);
  open(back);
  await until("Scanman asks again", async () => (await sheet()).includes("is already in your library"));
  await click("Replace");
  await until("the file's version took its place", () => {
    const all = fs.readdirSync(library).filter(inLibrary).map(manifestOf);
    return all.length === 3 && all.find((m) => m.id === edited.id)?.pages[0].editedText.includes("Edited elsewhere"); // (Reading may add its image tag.)
  });
  const binned = powershell("(New-Object -ComObject Shell.Application).Namespace(10).Items() | ForEach-Object Name");
  check("the old one is in the Recycle Bin", binned.split(/\r?\n/).includes("Maps"), binned);
  check("nothing half done is left", !fs.readdirSync(library).some((n) => n.startsWith(".incoming")));

  console.log("\nExport as a Scanman document");
  await until("the letters are chosen", async () => {
    await page(`[...document.querySelectorAll("aside nav .set")].find((s) => s.innerText.includes("kirjeet"))?.click()`);
    return (await selected()) === letters.manifest.name;
  });
  await click("Export");
  await until("the Export window is open", async () => (await sheet()).includes("Scanman Document"));
  await page(`[...document.querySelectorAll('[role="dialog"] label')].forEach((l) => {
    const box = l.querySelector("input");
    if (box.checked !== l.innerText.startsWith("Scanman Document")) box.click();
  })`);
  await wait(300);
  await screenshot("export");
  await click("Export");
  const title = letters.manifest.name;
  const exported = path.join(library, title, title, `${title}.scanman`);
  await until("the file is written", async () => fs.existsSync(exported) && !(await sheet()));
  await until("Explorer shows its folder", () => shownInExplorer().includes(path.dirname(exported)));
  await click("Export");
  await click("Export");
  await until("and written again over the first", async () => fs.existsSync(exported) && !(await sheet()));
  check("nothing half done is left", !fs.readdirSync(path.dirname(exported)).some((n) => n.endsWith(".tmp")));

  console.log("\nThe Import Document button and its picker");
  closeExplorer();
  const pick = async (file) => {
    await click("Import Document");
    // With window messages: keys typed don't get to it here.
    await until("the picker takes the file", () => powershell(`
      Add-Type -Namespace Try -Name Win -MemberDefinition '
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr FindWindowEx(IntPtr parent, IntPtr after, string kind, string title);
        [DllImport("user32.dll", CharSet = CharSet.Unicode)] public static extern IntPtr SendMessage(IntPtr window, uint message, IntPtr w, string text);
        [DllImport("user32.dll")] public static extern bool PostMessage(IntPtr window, uint message, IntPtr w, IntPtr l);
        [DllImport("user32.dll")] public static extern IntPtr GetDlgItem(IntPtr window, int id);'
      $none = [IntPtr]::Zero
      $picker = [Try.Win]::FindWindowEx($none, $none, '#32770', 'Choose a Scanman document to import')
      $name = $picker
      foreach ($kind in 'ComboBoxEx32', 'ComboBox', 'Edit') { if ($name -ne $none) { $name = [Try.Win]::FindWindowEx($name, $none, $kind, [NullString]::Value) } }
      if ($name -eq $none) { 'not yet' } else {
        Start-Sleep -Milliseconds 1000
        [void][Try.Win]::SendMessage($name, 0x000C, $none, '${file}')
        [void][Try.Win]::PostMessage([Try.Win]::GetDlgItem($picker, 1), 0x00F5, $none, $none)
        'done'
      }`).endsWith("done"));
  };
  const plain = path.join(os.homedir(), "scanman-try");
  fs.mkdirSync(plain, { recursive: true });
  await pick(writeDocument(newDocument("Picked"), path.join(plain, "picked.scanman")));
  await until("the document picked is in the library", () => inLibrary("Picked"));
  const damaged = path.join(plain, "damaged.scanman");
  fs.writeFileSync(damaged, fs.readFileSync(back).subarray(0, 3000));
  await pick(damaged);
  await until("a damaged file is refused", () => page(`[...document.querySelectorAll('.error[role="alert"]')].some((e) => e.innerText.includes("can't be imported"))`));
  await screenshot("damaged");

  console.log("\nWhat was exported, on the other person's computer");
  await quit();
  const received = path.join(work, "received.scanman");
  fs.copyFileSync(exported, received);
  const before = manifestOf(title);
  fs.rmSync(library, { recursive: true });
  open(received);
  await connect();
  await until("the document is in the library", () => inLibrary(title));
  await until("and is shown", async () => (await selected()) === title);
  const after = manifestOf(title);
  check("it's the same document", after.id === before.id && JSON.stringify(after.pages.map((p) => [p.id, p.editedText])) === JSON.stringify(before.pages.map((p) => [p.id, p.editedText])));
  letters.images.forEach((image, i) =>
    check(`page ${i + 1}'s image is the same`, image.equals(fs.readFileSync(path.join(library, title, "pages", after.pages[i].fileName)))));
  await screenshot("received");
  await quit();
}

// MARK: Updating

const installed = () => powershell("(Get-ItemProperty 'HKCU:\\Software\\Microsoft\\Windows\\CurrentVersion\\Uninstall\\Scanman').DisplayVersion");

async function updating() {
  fs.mkdirSync(shots, { recursive: true });
  check("the library isn't there yet", !fs.existsSync(library), library);
  openPort();
  execFileSync(installer, ["/S"], { stdio: "inherit" });
  const before = installed();
  check(`an older version is installed (${before})`, before && before !== version);

  // A document from before the update.
  const old = newDocument("From before");
  const pages = path.join(library, old.manifest.name, "pages");
  fs.mkdirSync(pages, { recursive: true });
  old.images.forEach((image, i) => fs.writeFileSync(path.join(pages, old.manifest.pages[i].fileName), image));
  fs.writeFileSync(path.join(library, old.manifest.name, "scanman.json"), JSON.stringify(old.manifest));

  const program = path.join(process.env.LOCALAPPDATA, "Scanman", "scanman.exe");
  spawn("explorer", [program], { stdio: "ignore" });
  await connect();
  await until("the document is shown", async () => (await selected()) === old.manifest.name, 60);
  await until("the language packs are offered", async () => (await sheet()).includes("English"));
  await click("Close");
  await until("Scanman tells of the new version by itself", () => page(`document.querySelector("aside").innerText.includes(${JSON.stringify(version)})`), 60);
  await screenshot("told");
  await click("Update");
  await until("the window says what happens", async () => (await sheet()).includes(`${version} is available`));
  await screenshot("available");
  await click("Update");
  await until("the new version is installed", () => installed() === version, 180);
  socket.close();
  await until("and has started by itself", async () => {
    const file = powershell("(Get-Process scanman).Path");
    return powershell(`(Get-Item '${file}').VersionInfo.ProductVersion`).startsWith(version);
  }, 120);
  await connect();
  await until("the document is still there", async () => (await names()).includes(old.manifest.name), 60);
  check("one Scanman is running", running() === 1, `${running()}`);
  await until("the language packs are offered", async () => (await sheet()).includes("English"));
  await click("Close");
  const maps = newDocument("Maps");
  open(writeDocument(maps, path.join(work, "maps.scanman")));
  await until("a Scanman document double-clicked is imported", () => inLibrary("Maps"));
  await until("and is shown", async () => (await selected()) === "Maps");
  await screenshot("updated");
  await quit();
}

(version ? updating() : main()).then(() => console.log("\nAll of it works."), async (e) => {
  console.error(`\n✗ ${e.stack}`);
  if (socket) {
    await screenshot("failed");
    console.error(await page("document.body.innerText").catch(() => ""));
  }
  screen("failed-screen");
  console.error(powershell("Get-CimInstance Win32_Process -Filter \"name='msedgewebview2.exe'\" | Select-Object -First 1 -ExpandProperty CommandLine"));
  try { console.error("library:", fs.readdirSync(library, { recursive: true })); } catch { /* not made */ }
  process.exitCode = 1;
}).finally(() => setTimeout(() => process.exit(), 500));
