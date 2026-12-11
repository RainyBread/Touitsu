const test = require("node:test");
const assert = require("node:assert/strict");
const Frame = require("./frame.js");

const ORIGIN = "http://127.0.0.1:8765";

test("strict CSP only allows the bridge nonce", () => {
  const csp = Frame.buildCsp({ origin: ORIGIN, strict: true, nonce: "abc123" });
  assert.match(csp, /script-src 'nonce-abc123'/);
  assert.doesNotMatch(csp, /script-src[^;]*unsafe-inline/);
  assert.match(csp, /connect-src 'none'/);
  assert.match(csp, /frame-src 'none'/);
  assert.match(csp, /default-src 'none'/);
});

test("strict sanitizer removes scripts and event handlers", () => {
  const html = '<p onclick="evil()">x</p><script>parent.x=1</script><a href="javascript:evil()">y</a>';
  const out = Frame.sanitizeStrict(html);
  assert.doesNotMatch(out, /<script/i);
  assert.doesNotMatch(out, /onclick/i);
  assert.doesNotMatch(out, /javascript:/i);
  assert.match(out, /<p>x<\/p>/);
});

test("strict sanitizer drops unclosed script/style tails but keeps complete style", () => {
  const html = '<p>ok</p><script>function evil(){return 1}<div>lost</div>';
  const out = Frame.sanitizeStrict(html);
  assert.match(out, /<p>ok<\/p>/);
  assert.doesNotMatch(out, /function evil|evil\s*\(|<div>lost/s);

  const style = '<p>ok</p><style>body{display:none}';
  assert.equal(Frame.sanitizeStrict(style), "<p>ok</p>");

  const complete = '<style>.entry{color:red}</style><p class="entry">ok</p>';
  const styled = Frame.sanitizeStrict(complete);
  assert.match(styled, /<style>\.entry\{color:red\}<\/style>/);
  assert.match(styled, /class="entry"/);
});

test("compat CSP keeps inline scripts and links connect-src", () => {
  const csp = Frame.buildCsp({ origin: ORIGIN, strict: false, allowExternal: true });
  assert.match(csp, /script-src 'unsafe-inline'/);
  assert.doesNotMatch(csp, /nonce-/);
  assert.match(csp, /connect-src .*https:/);
});

test("external resources are off by default and https-only when enabled", () => {
  const off = Frame.buildCsp({ origin: ORIGIN, strict: true, nonce: "n" });
  assert.doesNotMatch(off, /img-src[^;]*https:/);
  const on = Frame.buildCsp({ origin: ORIGIN, strict: true, nonce: "n", allowExternal: true });
  assert.match(on, /img-src[^;]*https:/);
  assert.match(on, /style-src[^;]*https:/);
});

test("frame document puts CSP meta in head and injects bridge nonce", () => {
  const doc = Frame.buildFrameDocument({
    html: "<p>猫</p>",
    origin: ORIGIN,
    nonce: "nonce42",
    strict: true,
  });
  assert.match(doc, /^<!doctype html><html lang="ja"><head><meta charset="utf-8">/);
  assert.match(doc, /http-equiv="Content-Security-Policy"/);
  assert.match(doc, /<script nonce="nonce42">/);
  assert.match(doc, /<p>猫<\/p>/);
  assert.doesNotMatch(doc, /<script>parent/);
  // The bridge must be parsed before arbitrary dictionary markup.
  assert.ok(doc.indexOf('<script nonce="nonce42">') < doc.indexOf("</head>"));
  assert.match(doc, /function copyText\(\)/);
  assert.match(doc, /visible-entry/);
  // Touch long-press does not always emit mouseup in mobile in-app browsers.
  assert.match(doc, /selectionchange/);
  assert.match(doc, /touchend/);
});

test("strict mode strips dictionary document wrappers", () => {
  const doc = Frame.buildFrameDocument({
    html: "<html><head><title>x</title></head><body><p>ok</p></body></html>",
    origin: ORIGIN,
    nonce: "n",
    strict: true,
  });
  assert.doesNotMatch(doc, /<title>/);
  assert.match(doc, /<p>ok<\/p>/);
});

test("makeNonce returns a stable-length hex string", () => {
  const nonce = Frame.makeNonce();
  assert.match(nonce, /^[0-9a-f]{32}$/);
});
