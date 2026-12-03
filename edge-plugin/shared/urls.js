/* Local-server URL rules. Only loopback HTTP origins are accepted so a
 * selected word can never be sent to an arbitrary host. UMD: window/self
 * .TouitsuEdgeUrls + CommonJS. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuEdgeUrls = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var LOCAL_HOSTS = ["127.0.0.1", "localhost"];

  /* Accept only http://127.0.0.1[:port] / http://localhost[:port] and
   * return the normalized origin (no trailing slash), or null. */
  function normalizeOrigin(raw) {
    if (typeof raw !== "string") return null;
    var text = raw.trim();
    if (!text) return null;
    var url;
    try {
      url = new URL(text);
    } catch (e) {
      return null;
    }
    if (url.protocol !== "http:") return null;
    if (LOCAL_HOSTS.indexOf(url.hostname) < 0) return null;
    if (url.username || url.password) return null;
    if (url.search || url.hash) return null;
    if (url.pathname !== "/" && url.pathname !== "") return null;
    return url.origin;
  }

  function isLocalOrigin(origin) {
    return normalizeOrigin(origin) === origin;
  }

  /* Only fixed API paths are allowed; callers never pass a full URL. */
  function apiUrl(origin, path, params) {
    var base = normalizeOrigin(origin);
    if (!base) throw new Error("invalid local origin");
    if (typeof path !== "string" || path.indexOf("/api/") !== 0) {
      throw new Error("API path must start with /api/");
    }
    var url = base + path;
    var qs = toQuery(params);
    return qs ? url + "?" + qs : url;
  }

  /* Lookup deep link consumed by web/app.js: /?q=...&trim=1 */
  function lookupUrl(origin, word, trim) {
    var base = normalizeOrigin(origin);
    if (!base) throw new Error("invalid local origin");
    var params = { q: String(word == null ? "" : word) };
    if (trim) params.trim = "1";
    return base + "/?" + toQuery(params);
  }

  function toQuery(params) {
    if (!params) return "";
    var search = new URLSearchParams();
    Object.keys(params).forEach(function (key) {
      var value = params[key];
      if (value == null) return;
      search.set(key, String(value));
    });
    return search.toString();
  }

  function tabPattern(origin) {
    var base = normalizeOrigin(origin);
    if (!base) throw new Error("invalid local origin");
    var host = new URL(base).hostname;
    return "http://" + host + "/*";
  }

  function originMatchesUrl(origin, url) {
    var base = normalizeOrigin(origin);
    if (!base || typeof url !== "string") return false;
    try {
      return new URL(url).origin === base;
    } catch (e) {
      return false;
    }
  }

  return {
    LOCAL_HOSTS: LOCAL_HOSTS,
    normalizeOrigin: normalizeOrigin,
    isLocalOrigin: isLocalOrigin,
    apiUrl: apiUrl,
    lookupUrl: lookupUrl,
    tabPattern: tabPattern,
    originMatchesUrl: originMatchesUrl,
  };
});
