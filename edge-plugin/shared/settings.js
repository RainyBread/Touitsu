/* Extension settings. The server origin is restricted to loopback HTTP by
 * shared/urls.js. UMD: window/self.TouitsuEdgeSettings + CommonJS. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) {
    module.exports = factory(require("./urls.js"));
  } else {
    root.TouitsuEdgeSettings = factory(root.TouitsuEdgeUrls);
  }
})(typeof self !== "undefined" ? self : this, function (urls) {
  "use strict";

  var STORAGE_KEY = "touitsu.edge.settings.v1";
  var SCHEMA_VERSION = 1;
  var DEFAULT_ORIGIN = "http://127.0.0.1:8765";

  var DEFAULTS = {
    schemaVersion: SCHEMA_VERSION,
    serverOrigin: DEFAULT_ORIGIN,
    selectionEnabled: true,
    capsuleEnabled: true,
    reuseLookupTab: true,
    pitchMode: "inflected",
    overlayTheme: "system",
  };

  function bool(value, fallback) {
    return typeof value === "boolean" ? value : fallback;
  }

  function normalizeSettings(raw) {
    var input = raw && typeof raw === "object" ? raw : {};
    var origin = urls ? urls.normalizeOrigin(input.serverOrigin) : null;
    return {
      schemaVersion: SCHEMA_VERSION,
      serverOrigin: origin || DEFAULT_ORIGIN,
      selectionEnabled: bool(input.selectionEnabled, DEFAULTS.selectionEnabled),
      capsuleEnabled: bool(input.capsuleEnabled, DEFAULTS.capsuleEnabled),
      reuseLookupTab: bool(input.reuseLookupTab, DEFAULTS.reuseLookupTab),
      pitchMode: input.pitchMode === "lemma" ? "lemma" : "inflected",
      overlayTheme:
        input.overlayTheme === "light" || input.overlayTheme === "dark"
          ? input.overlayTheme
          : "system",
    };
  }

  function storageAvailable() {
    return (
      typeof chrome !== "undefined" &&
      chrome.storage &&
      chrome.storage.local &&
      typeof chrome.storage.local.get === "function"
    );
  }

  function load() {
    if (!storageAvailable()) {
      return Promise.resolve(normalizeSettings(DEFAULTS));
    }
    return new Promise(function (resolve) {
      try {
        chrome.storage.local.get(STORAGE_KEY, function (items) {
          if (chrome.runtime && chrome.runtime.lastError) {
            resolve(normalizeSettings(DEFAULTS));
            return;
          }
          resolve(normalizeSettings(items && items[STORAGE_KEY]));
        });
      } catch (e) {
        resolve(normalizeSettings(DEFAULTS));
      }
    });
  }

  function save(patch) {
    return load().then(function (loaded) {
      var current = normalizeSettings(Object.assign({}, loaded, patch));
      if (!storageAvailable()) return current;
      return new Promise(function (resolve) {
        var items = {};
        items[STORAGE_KEY] = current;
        try {
          chrome.storage.local.set(items, function () {
            resolve(current);
          });
        } catch (e) {
          resolve(current);
        }
      });
    });
  }

  function useExtensionPages() {
    return typeof chrome !== "undefined" && chrome.storage;
  }

  return {
    STORAGE_KEY: STORAGE_KEY,
    SCHEMA_VERSION: SCHEMA_VERSION,
    DEFAULT_ORIGIN: DEFAULT_ORIGIN,
    DEFAULTS: DEFAULTS,
    normalizeSettings: normalizeSettings,
    load: load,
    save: save,
    useExtensionPages: useExtensionPages,
  };
});
