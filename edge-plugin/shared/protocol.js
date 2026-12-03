/* Message contract shared by the content script, popup/options and the
 * background service worker. UMD: window/self.TouitsuEdgeProtocol +
 * CommonJS, matching the web/lib/*.js convention. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuEdgeProtocol = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var VERSION = 1;

  var TYPES = {
    PITCH_REQUEST: "pitch.request",
    PEEK_REQUEST: "peek.request",
    REQUEST_CANCEL: "request.cancel",
    LOOKUP_OPEN: "lookup.open",
    APP_OPEN: "app.open",
    HEALTH_CHECK: "health.check",
  };

  var ERRORS = {
    INVALID_REQUEST: "invalid_request",
    INVALID_SERVER: "invalid_server",
    NETWORK: "network",
    TIMEOUT: "timeout",
    HTTP: "http",
    FORBIDDEN: "forbidden",
    PARSE: "parse",
    CANCELLED: "cancelled",
    TOO_LONG: "too_long",
    TAB_ERROR: "tab_error",
    EXTENSION_RELOADED: "extension_reloaded",
  };

  var TIMEOUTS = {
    pitch: 15000,
    peek: 10000,
    health: 2500,
    pitchProbe: 8000,
    lookupHealth: 1200,
  };

  var LIMITS = {
    queryChars: 10000,
    wordChars: 10000,
  };

  function error(code, message, status) {
    var out = { code: code, message: message };
    if (status != null) out.status = status;
    return { ok: false, error: out };
  }

  function ok(data) {
    return { ok: true, data: data };
  }

  return {
    VERSION: VERSION,
    TYPES: TYPES,
    ERRORS: ERRORS,
    TIMEOUTS: TIMEOUTS,
    LIMITS: LIMITS,
    error: error,
    ok: ok,
  };
});
