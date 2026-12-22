"use strict";

const test = require("node:test");
const assert = require("node:assert/strict");

const settings = require("../shared/settings.js");

test("defaults favor the full selection experience", () => {
  assert.equal(settings.DEFAULTS.serverOrigin, "http://127.0.0.1:8765");
  assert.equal(settings.DEFAULTS.selectionEnabled, true);
  assert.equal(settings.DEFAULTS.capsuleEnabled, true);
  assert.equal(settings.DEFAULTS.reuseLookupTab, true);
  assert.equal(settings.DEFAULTS.pitchMode, "inflected");
  assert.equal(settings.DEFAULTS.overlayTheme, "system");
  assert.equal(settings.SCHEMA_VERSION, 1);
});

test("pitch mode defaults to inflected and validates persisted values", () => {
  assert.equal(settings.normalizeSettings({}).pitchMode, "inflected");
  assert.equal(settings.normalizeSettings({ pitchMode: "lemma" }).pitchMode, "lemma");
  assert.equal(
    settings.normalizeSettings({ pitchMode: "garbage" }).pitchMode,
    "inflected"
  );
});

test("overlay theme normalizes to system/light/dark", () => {
  assert.equal(settings.normalizeSettings({}).overlayTheme, "system");
  assert.equal(
    settings.normalizeSettings({ overlayTheme: "dark" }).overlayTheme,
    "dark"
  );
  assert.equal(
    settings.normalizeSettings({ overlayTheme: "light" }).overlayTheme,
    "light"
  );
  assert.equal(
    settings.normalizeSettings({ overlayTheme: "sepia" }).overlayTheme,
    "system"
  );
});

test("normalizes origins and falls back to the default", () => {
  assert.equal(
    settings.normalizeSettings({
      serverOrigin: "http://127.0.0.1:9999/",
    }).serverOrigin,
    "http://127.0.0.1:9999"
  );
  assert.equal(
    settings.normalizeSettings({
      serverOrigin: "http://example.com",
    }).serverOrigin,
    settings.DEFAULT_ORIGIN
  );
  assert.equal(
    settings.normalizeSettings({ serverOrigin: "not a url" }).serverOrigin,
    settings.DEFAULT_ORIGIN
  );
});

test("only strict booleans override defaults", () => {
  const normalized = settings.normalizeSettings({
    selectionEnabled: false,
    capsuleEnabled: "false",
    reuseLookupTab: 0,
  });
  assert.equal(normalized.selectionEnabled, false);
  assert.equal(normalized.capsuleEnabled, true);
  assert.equal(normalized.reuseLookupTab, true);
  assert.equal(normalized.schemaVersion, 1);
});

test("load and save work without chrome.storage (Node tests)", async () => {
  assert.deepEqual(await settings.load(), settings.normalizeSettings(settings.DEFAULTS));
  const saved = await settings.save({ capsuleEnabled: false });
  assert.equal(saved.capsuleEnabled, false);
  assert.equal(saved.selectionEnabled, true);
  assert.equal(saved.serverOrigin, settings.DEFAULT_ORIGIN);
});
