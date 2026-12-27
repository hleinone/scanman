import assert from "node:assert/strict";
import { test } from "node:test";
// @ts-expect-error: a script without types
import { checkSignature, manifest } from "../../scripts/update-manifest.mjs";

// Made with `tauri signer sign --app-version 1.2.3` and keys thrown away since.
const data = Buffer.from("hello\n");
const key = "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IDcwMjQ5RjNEQUU2RDg1NjEKUldSaGhXMnVQWjhrY0xNZ0xlS0dldXQ1Mmg5MCs4OWx1aFcybWJYZlFpVm12VmtQT1FHZXVnOU0K";
const otherKey = "dW50cnVzdGVkIGNvbW1lbnQ6IG1pbmlzaWduIHB1YmxpYyBrZXk6IEE0NjI3MkM5NkYxMEQ4MEIKUldRTDJCQnZ5WEppcE54QzEzZElKTk5xTktSd2FMaFRQcnRWc1djTDlib3hGRVl4dVhOWFZJamcK";
const signature = "dW50cnVzdGVkIGNvbW1lbnQ6IHNpZ25hdHVyZSBmcm9tIHRhdXJpIHNlY3JldCBrZXkKUlVSaGhXMnVQWjhrY0Y1MXEwRFUwZm40YzFFMmVCZ0NsMGxiaVZ6bGl0V09LRCtCQTh0U1dFRkMyZDRybTlVVzYxaVN4K1dCUkl1YnpSaEtjbzUva3NJUHRNOFFkTUZoRkFBPQp0cnVzdGVkIGNvbW1lbnQ6IHRpbWVzdGFtcDoxNzk4Mzk0OTc4CWZpbGU6Zgl2ZXJzaW9uOjEuMi4zCktQdlRLc3g2dFErYVMra3lHbVo2d1NWRVAyWmFtZzFLbFRaSUZUaGdyZUxUV3c4bDU1ZUxOa25YZmYxQkNvZCtFODZDODQrd0V2Njg3UXlHclZDZUJnPT0K";

test("a release is only announced with signatures installed copies accept", () => {
  checkSignature(data, signature, key, "1.2.3");
  assert.throws(() => checkSignature(data, signature, otherKey, "1.2.3"), /another key/);
  assert.throws(() => checkSignature(Buffer.from("other"), signature, key, "1.2.3"), /isn't of this file/);
  assert.throws(() => checkSignature(data, signature, key, "1.2.4"), /signed for version 1.2.3/);
  assert.throws(() => checkSignature(data, signature, "", "1.2.3"), /no plugins.updater.pubkey/);
});

test("both kinds of Mac get the universal application", () => {
  const m = manifest("1.2.3", { name: "a.tar.gz", signature: "m" }, { name: "b.exe", signature: "w" }, "2026-12-27T00:00:00Z");
  assert.deepEqual(m.platforms["darwin-aarch64"], m.platforms["darwin-x86_64"]);
  assert.equal(m.platforms["windows-x86_64"].url, "https://github.com/hleinone/scanman/releases/download/v1.2.3/b.exe");
});
