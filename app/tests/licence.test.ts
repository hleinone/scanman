import { test } from "node:test";
import assert from "node:assert/strict";
import { licenceWords } from "../src/lib/licence.ts";

const en = { and: "and", or: "or" };
const fi = { and: "ja", or: "tai" };

test("licence expressions in words", () => {
  assert.equal(licenceWords("(GPL-3.0 OR LGPL-3.0 OR MPL-2.0)", en), "GPL-3.0, LGPL-3.0 or MPL-2.0");
  assert.equal(licenceWords("(MIT AND BSD)", en), "MIT and BSD");
  assert.equal(licenceWords("GPL-2.0 OR GPL-3.0", fi), "GPL-2.0 tai GPL-3.0");
  assert.equal(licenceWords("(GPL-3.0 OR LGPL-3.0 OR MPL-2.0)", fi), "GPL-3.0, LGPL-3.0 tai MPL-2.0");
  assert.equal(licenceWords("GPL-2.0-or-later", en), "GPL-2.0-or-later");
});

test("a mix keeps the parentheses it needs", () => {
  assert.equal(licenceWords("MIT OR (Apache-2.0 AND BSD-3-Clause)", en), "MIT or (Apache-2.0 and BSD-3-Clause)");
  assert.equal(licenceWords("MIT OR Apache-2.0 AND BSD-3-Clause", en), "MIT or (Apache-2.0 and BSD-3-Clause)");
  assert.equal(licenceWords("(MIT OR Apache-2.0) AND Zlib", fi), "(MIT tai Apache-2.0) ja Zlib");
  assert.equal(licenceWords("(A OR (B OR C))", en), "A, B or C");
  assert.equal(licenceWords("GPL-2.0 WITH Classpath-exception-2.0 OR MIT", en), "GPL-2.0 WITH Classpath-exception-2.0 or MIT");
});

test("what doesn't parse is shown as it is", () => {
  assert.equal(licenceWords("(MIT OR", en), "(MIT OR");
  assert.equal(licenceWords("", en), "");
});
