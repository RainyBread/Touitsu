"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");

const urls = require("../shared/urls.js");

test("normalizeOrigin accepts only loopback HTTP origins", () => {
  assert.equal(
    urls.normalizeOrigin("http://127.0.0.1:8765"),
    "http://127.0.0.1:8765"
  );
  assert.equal(
    urls.normalizeOrigin("  http://localhost:9000/  "),
    "http://localhost:9000"
  );
  assert.equal(urls.normalizeOrigin("http://localhost"), "http://localhost");
});

test("normalizeOrigin rejects paths, credentials, HTTPS and remote hosts", () => {
  const bad = [
    "",
    "not a url",
    "https://127.0.0.1:8765",
    "http://127.0.0.1:8765/path",
    "http://127.0.0.1:8765/?x=1",
    "http://127.0.0.1:8765/#x",
    "http://user:pass@127.0.0.1:8765",
    "http://127.0.0.1.evil.example:8765",
    "http://example.com",
    "ftp://127.0.0.1:8765",
  ];
  bad.forEach((value) => assert.equal(urls.normalizeOrigin(value), null, value));
});

test("apiUrl only accepts fixed /api paths and encodes params", () => {
  assert.equal(
    urls.apiUrl("http://127.0.0.1:8765", "/api/pitch", { q: "猫" }),
    "http://127.0.0.1:8765/api/pitch?q=%E7%8C%AB"
  );
  assert.equal(
    urls.apiUrl("http://127.0.0.1:8765", "/api/network"),
    "http://127.0.0.1:8765/api/network"
  );
  assert.throws(
    () => urls.apiUrl("http://127.0.0.1:8765", "https://evil.example/"),
    /API path/
  );
  assert.throws(
    () => urls.apiUrl("http://example.com", "/api/pitch"),
    /invalid local origin/
  );
});

test("lookupUrl produces the web app deep link", () => {
  assert.equal(
    urls.lookupUrl("http://127.0.0.1:8765/", "猫", true),
    "http://127.0.0.1:8765/?q=%E7%8C%AB&trim=1"
  );
  assert.equal(
    urls.lookupUrl("http://localhost:9000", "hello world", false),
    "http://localhost:9000/?q=hello+world"
  );
});

test("tabPattern and originMatchesUrl never match lookalike hosts", () => {
  assert.equal(urls.tabPattern("http://127.0.0.1:8765"), "http://127.0.0.1/*");
  assert.equal(urls.tabPattern("http://localhost:9000"), "http://localhost/*");
  assert.equal(
    urls.originMatchesUrl(
      "http://127.0.0.1:8765",
      "http://127.0.0.1:8765/?q=%E7%8C%AB"
    ),
    true
  );
  assert.equal(
    urls.originMatchesUrl("http://127.0.0.1:8765", "http://127.0.0.1:8766/"),
    false
  );
  assert.equal(
    urls.originMatchesUrl(
      "http://127.0.0.1:8765",
      "http://127.0.0.1:8765.evil.example/"
    ),
    false
  );
});
