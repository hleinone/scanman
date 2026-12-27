#!/usr/bin/env node
// Writes latest.json, which tells installed copies of Scanman of a new version:
//   node scripts/update-manifest.mjs VERSION MAC_ARCHIVE WINDOWS_INSTALLER OUTPUT
// Each file must have its signature beside it (<file>.sig, made with `tauri signer sign
// --app-version VERSION`). The signatures are checked here first, with the public key that is
// built into the application (plugins.updater.pubkey in tauri.conf.json) and for this version:
// installed copies would refuse a release signed with another key.
import { createHash, createPublicKey, verify } from "node:crypto";
import { readFileSync, writeFileSync } from "node:fs";
import { basename } from "node:path";
import { pathToFileURL } from "node:url";

const DOWNLOADS = "https://github.com/hleinone/scanman/releases/download";

/** Text in Base64, as Tauri writes minisign's files, in lines. */
const lines = (base64) => Buffer.from(base64, "base64").toString("utf8").split("\n").map((l) => l.trimEnd());

function ed25519(key, data, signature) {
  // The raw key as an SPKI one, which is what Node reads.
  const der = Buffer.concat([Buffer.from("302a300506032b6570032100", "hex"), key]);
  return verify(null, data, createPublicKey({ key: der, format: "der", type: "spki" }), signature);
}

/** Throws unless `signature` (a .sig file's text) is `pubkey`'s, of `data`, for `version`. */
export function checkSignature(data, signature, pubkey, version) {
  if (!pubkey) throw new Error("tauri.conf.json has no plugins.updater.pubkey");
  // Both start with the algorithm (2 bytes) and the key's id (8).
  const key = Buffer.from(lines(pubkey)[1] ?? "", "base64");
  const [, packed, comment, global] = lines(signature);
  const sig = Buffer.from(packed ?? "", "base64");
  if (key.length !== 42 || sig.length !== 74 || !comment?.startsWith("trusted comment: ")) throw new Error("not a minisign key and signature");
  if (!sig.subarray(2, 10).equals(key.subarray(2, 10))) throw new Error("signed with another key than tauri.conf.json's");
  if (sig.subarray(0, 2).toString() !== "ED") throw new Error("not a prehashed signature");
  const hash = createHash("blake2b512").update(data).digest();
  if (!ed25519(key.subarray(10), hash, sig.subarray(10))) throw new Error("the signature isn't of this file");
  const trusted = comment.slice("trusted comment: ".length);
  if (!ed25519(key.subarray(10), Buffer.concat([sig.subarray(10), Buffer.from(trusted)]), Buffer.from(global ?? "", "base64"))) {
    throw new Error("the signature's comment was changed");
  }
  const signed = trusted.split("\t").find((f) => f.startsWith("version:"))?.slice("version:".length);
  if (signed !== version) throw new Error(`signed for version ${signed ?? "(none)"}, not ${version}`);
}

export function manifest(version, mac, windows, date) {
  const download = (file) => ({ url: `${DOWNLOADS}/v${version}/${file.name}`, signature: file.signature });
  return {
    version,
    pub_date: date,
    platforms: {
      // The same universal application for both.
      "darwin-aarch64": download(mac),
      "darwin-x86_64": download(mac),
      "windows-x86_64": download(windows),
    },
  };
}

function main() {
  const [version, macPath, windowsPath, output] = process.argv.slice(2);
  if (!output) throw new Error("usage: update-manifest.mjs VERSION MAC_ARCHIVE WINDOWS_INSTALLER OUTPUT");
  const config = JSON.parse(readFileSync(new URL("../app/src-tauri/tauri.conf.json", import.meta.url), "utf8"));
  const [mac, windows] = [macPath, windowsPath].map((path) => {
    const signature = readFileSync(`${path}.sig`, "utf8").trim();
    try {
      checkSignature(readFileSync(path), signature, config.plugins.updater.pubkey, version);
    } catch (e) {
      throw new Error(`${path}: ${e.message}`);
    }
    return { name: basename(path), signature };
  });
  writeFileSync(output, JSON.stringify(manifest(version, mac, windows, new Date().toISOString()), null, 2) + "\n");
  console.log(`${output}: ${version}, signatures right`);
}

if (process.argv[1] && import.meta.url === pathToFileURL(process.argv[1]).href) {
  try { main(); } catch (e) { console.error(e.message); process.exit(1); }
}
