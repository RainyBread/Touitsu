"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");
const fs = require("node:fs");
const path = require("node:path");

const edgeRoot = path.resolve(__dirname, "..");
const manifest = JSON.parse(
  fs.readFileSync(path.join(edgeRoot, "manifest.json"), "utf8")
);
const pkg = JSON.parse(
  fs.readFileSync(path.join(edgeRoot, "package.json"), "utf8")
);

function exists(rel) {
  return fs.existsSync(path.join(edgeRoot, rel));
}

test("manifest is MV3 with a mirrored package version", () => {
  assert.equal(manifest.manifest_version, 3);
  assert.match(manifest.version, /^\d+\.\d+\.\d+$/);
  assert.equal(manifest.version, pkg.version);
  assert.equal(pkg.private, true);
});

test("permissions stay minimal and loopback-only", () => {
  assert.deepEqual(manifest.permissions, ["storage"]);
  assert.deepEqual(manifest.host_permissions, [
    "http://127.0.0.1/*",
    "http://localhost/*",
  ]);
  assert.equal(manifest.permissions.includes("tabs"), false);
  assert.equal(manifest.permissions.includes("scripting"), false);
  assert.equal(manifest.web_accessible_resources, undefined);
});

test("content script files exist and load in dependency order", () => {
  const scripts = manifest.content_scripts;
  assert.equal(scripts.length, 1);
  const entry = scripts[0];
  assert.deepEqual(entry.matches, ["<all_urls>"]);
  assert.equal(entry.all_frames, true);
  assert.equal(entry.run_at, "document_idle");
  assert.deepEqual(entry.js, [
    "vendor/pitch.js",
    "vendor/searchstate.js",
    "shared/protocol.js",
    "shared/urls.js",
    "shared/settings.js",
    "content/overlay-styles.js",
    "content/position.js",
    "content/main.js",
  ]);
  entry.js.forEach((rel) => assert.ok(exists(rel), `missing ${rel}`));
  assert.ok(entry.exclude_matches.includes("https://microsoftedge.microsoft.com/addons/*"));
});

test("background, action, options and icons exist", () => {
  assert.equal(manifest.background.service_worker, "background/service-worker.js");
  assert.ok(exists(manifest.background.service_worker));
  assert.ok(exists(manifest.action.default_popup));
  assert.ok(exists(manifest.options_ui.page));
  Object.values(manifest.icons).forEach((rel) => {
    assert.ok(exists(rel), `missing ${rel}`);
    assert.ok(fs.statSync(path.join(edgeRoot, rel)).size > 0, `empty ${rel}`);
  });
});

test("options and popup version fallbacks match the manifest", () => {
  for (const rel of ["options/options.html", "popup/popup.html"]) {
    const html = fs.readFileSync(path.join(edgeRoot, rel), "utf8");
    assert.match(html, new RegExp(`v<span id="version">${manifest.version}</span>`));
  }
  const options = fs.readFileSync(
    path.join(edgeRoot, "options/options.html"), "utf8"
  );
  assert.match(options, new RegExp(`Touitsu Edge Plugin · ${manifest.version}`));
});

test("offline page and docs referenced by the extension exist", () => {
  ["pages/offline.html", "pages/offline.css", "pages/offline.js"].forEach(
    (rel) => assert.ok(exists(rel), `missing ${rel}`)
  );
  ["README.md", "CHANGELOG.md", "docs/design.md", "docs/development.md"].forEach(
    (rel) => assert.ok(exists(rel), `missing ${rel}`)
  );
});
