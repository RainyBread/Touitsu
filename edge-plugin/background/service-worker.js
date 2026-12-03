/* The extension's only network client.
 *
 * Content scripts cannot fetch the local API directly: they use the page
 * origin and the server's heavy-GET guard rejects Sec-Fetch-Site:
 * cross-site. Extension service-worker requests carry Sec-Fetch-Site: none
 * and are CORS-exempt because host_permissions covers localhost. */
importScripts(
  "/shared/protocol.js",
  "/shared/urls.js",
  "/shared/settings.js"
);

const P = self.TouitsuEdgeProtocol;
const U = self.TouitsuEdgeUrls;
const S = self.TouitsuEdgeSettings;

const SESSION_TAB_KEY = "touitsuLookupTabId";
const controllers = new Map();
let memoryTabId = null;

function errorText(err) {
  return (err && err.message) || String(err || "未知错误");
}

/* Fetch JSON with a timeout and optional external cancellation. */
async function fetchJson(url, timeoutMs, signal) {
  const controller = new AbortController();
  let timedOut = false;
  const timer = setTimeout(() => {
    timedOut = true;
    controller.abort();
  }, timeoutMs);
  const onAbort = () => controller.abort();
  if (signal) {
    if (signal.aborted) {
      clearTimeout(timer);
      const err = new Error("请求已取消");
      err.code = "cancelled";
      throw err;
    }
    signal.addEventListener("abort", onAbort, { once: true });
  }
  try {
    const response = await fetch(url, {
      credentials: "omit",
      cache: "no-store",
      signal: controller.signal,
      headers: { Accept: "application/json" },
    });
    if (!response.ok) {
      const err = new Error("本地服务返回 HTTP " + response.status);
      err.status = response.status;
      throw err;
    }
    try {
      return await response.json();
    } catch (e) {
      const err = new Error("本地服务返回的不是有效 JSON");
      err.code = "parse";
      throw err;
    }
  } catch (err) {
    if (timedOut) {
      const timeout = new Error("请求超时");
      timeout.code = "timeout";
      throw timeout;
    }
    throw err;
  } finally {
    clearTimeout(timer);
    if (signal) signal.removeEventListener("abort", onAbort);
  }
}

function mapFetchError(err, signal) {
  if (err && err.code === "timeout") {
    return P.error(P.ERRORS.TIMEOUT, "本地词典服务响应超时");
  }
  if (err && err.code === "parse") {
    return P.error(P.ERRORS.PARSE, errorText(err));
  }
  if (err && err.status === 403) {
    return P.error(
      P.ERRORS.FORBIDDEN,
      "本地服务拒绝了跨站请求（403）。请确认插件通过后台 Service Worker 请求，并查看 docs/api.md。",
      403
    );
  }
  if (err && err.status) {
    return P.error(P.ERRORS.HTTP, errorText(err), err.status);
  }
  if (
    (signal && signal.aborted) ||
    (err && (err.code === "cancelled" || err.name === "AbortError"))
  ) {
    return P.error(P.ERRORS.CANCELLED, "请求已取消");
  }
  return P.error(
    P.ERRORS.NETWORK,
    "无法连接本地词典服务，请先运行 Touitsu（start.bat 或 python -m touitsu serve）。"
  );
}

function laneFor(sender, kind) {
  const tabId = sender.tab && sender.tab.id != null ? sender.tab.id : 0;
  const frameId = sender.frameId != null ? sender.frameId : 0;
  return tabId + ":" + frameId + ":" + kind;
}

/* A new request in the same tab/frame/kind supersedes the previous one, and
 * an explicit request.cancel aborts by id. */
function beginRequest(requestId, lane) {
  if (lane) {
    for (const [id, record] of controllers) {
      if (record.lane === lane) {
        try {
          record.controller.abort();
        } catch (e) {
          /* ignore */
        }
        controllers.delete(id);
      }
    }
  }
  const controller = new AbortController();
  controllers.set(requestId, { controller, lane });
  return controller;
}

function endRequest(requestId) {
  controllers.delete(requestId);
}

function validText(value) {
  if (typeof value !== "string") return "";
  return value.trim();
}

async function activeSettings() {
  return S.load();
}

async function handlePitch(message, sender) {
  const q = validText(message.q);
  if (!q) return P.error(P.ERRORS.INVALID_REQUEST, "缺少查询文本");
  if (q.length > P.LIMITS.queryChars) {
    return P.error(P.ERRORS.TOO_LONG, "选区过长，无法生成读音");
  }
  const settings = await activeSettings();
  const origin = U.normalizeOrigin(settings.serverOrigin);
  if (!origin) return P.error(P.ERRORS.INVALID_SERVER, "本地服务地址无效");

  const requestId = String(message.requestId || "");
  if (!requestId) return P.error(P.ERRORS.INVALID_REQUEST, "缺少请求编号");
  const controller = beginRequest(requestId, laneFor(sender, "pitch"));
  try {
    const data = await fetchJson(
      U.apiUrl(origin, "/api/pitch", { q: q }),
      P.TIMEOUTS.pitch,
      controller.signal
    );
    return P.ok(data);
  } catch (err) {
    return mapFetchError(err, controller.signal);
  } finally {
    endRequest(requestId);
  }
}

async function handlePeek(message, sender) {
  const q = validText(message.q);
  if (!q) return P.error(P.ERRORS.INVALID_REQUEST, "缺少预览词");
  if (q.length > P.LIMITS.queryChars) {
    return P.error(P.ERRORS.TOO_LONG, "预览词过长");
  }
  const settings = await activeSettings();
  const origin = U.normalizeOrigin(settings.serverOrigin);
  if (!origin) return P.error(P.ERRORS.INVALID_SERVER, "本地服务地址无效");

  const requestId = String(message.requestId || "");
  if (!requestId) return P.error(P.ERRORS.INVALID_REQUEST, "缺少请求编号");
  const controller = beginRequest(requestId, laneFor(sender, "peek"));
  try {
    const data = await fetchJson(
      U.apiUrl(origin, "/api/peek", { q: q }),
      P.TIMEOUTS.peek,
      controller.signal
    );
    return P.ok(data);
  } catch (err) {
    return mapFetchError(err, controller.signal);
  } finally {
    endRequest(requestId);
  }
}

async function getRememberedTabId() {
  try {
    if (chrome.storage.session) {
      const items = await chrome.storage.session.get(SESSION_TAB_KEY);
      return items[SESSION_TAB_KEY] || null;
    }
  } catch (e) {
    /* session storage unavailable */
  }
  return memoryTabId;
}

async function rememberTabId(tabId) {
  memoryTabId = tabId;
  try {
    if (chrome.storage.session) {
      const items = {};
      items[SESSION_TAB_KEY] = tabId;
      await chrome.storage.session.set(items);
    }
  } catch (e) {
    /* keep the in-memory fallback */
  }
}

async function forgetTabId() {
  memoryTabId = null;
  try {
    if (chrome.storage.session) {
      await chrome.storage.session.remove(SESSION_TAB_KEY);
    }
  } catch (e) {
    /* ignore */
  }
}

async function findReusableTab(origin) {
  const remembered = await getRememberedTabId();
  if (!remembered) return null;
  let tabs = [];
  try {
    tabs = await chrome.tabs.query({ url: U.tabPattern(origin) });
  } catch (e) {
    return null;
  }
  return (
    tabs.find(function (tab) {
      return (
        tab.id === remembered &&
        tab.url &&
        U.originMatchesUrl(origin, tab.url)
      );
    }) || null
  );
}

async function openAppTab(origin, url, settings) {
  try {
    if (settings.reuseLookupTab) {
      const existing = await findReusableTab(origin);
      if (existing) {
        const tab = await chrome.tabs.update(existing.id, {
          url: url,
          active: true,
        });
        const tabId = (tab && tab.id) || existing.id;
        if (tab && tab.windowId != null) {
          try {
            await chrome.windows.update(tab.windowId, { focused: true });
          } catch (e) {
            /* window may be gone */
          }
        }
        await rememberTabId(tabId);
        return P.ok({ tabId: tabId, reused: true });
      }
    }
    const created = await chrome.tabs.create({ url: url, active: true });
    await rememberTabId(created.id);
    return P.ok({ tabId: created.id, reused: false });
  } catch (err) {
    return P.error(
      P.ERRORS.TAB_ERROR,
      "无法打开查词标签页：" + errorText(err)
    );
  }
}

function offlinePageUrl(origin, word, trim) {
  const params = new URLSearchParams({
    q: word,
    trim: trim ? "1" : "0",
    server: origin,
  });
  return chrome.runtime.getURL("pages/offline.html") + "?" + params.toString();
}

async function handleLookup(message, sender) {
  const word = validText(message.word);
  if (!word) return P.error(P.ERRORS.INVALID_REQUEST, "缺少查词文本");
  if (word.length > P.LIMITS.wordChars) {
    return P.error(P.ERRORS.TOO_LONG, "选区过长，无法打开查词页");
  }
  const settings = await activeSettings();
  const origin = U.normalizeOrigin(settings.serverOrigin);
  if (!origin) return P.error(P.ERRORS.INVALID_SERVER, "本地服务地址无效");
  const trim = !!message.trim;

  let reachable = false;
  try {
    await fetchJson(
      U.apiUrl(origin, "/api/network"),
      P.TIMEOUTS.lookupHealth
    );
    reachable = true;
  } catch (err) {
    reachable = false;
  }
  if (!reachable) {
    try {
      const created = await chrome.tabs.create({
        url: offlinePageUrl(origin, word, trim),
        active: true,
      });
      await forgetTabId();
      return P.ok({ tabId: created.id, offline: true });
    } catch (err) {
      return P.error(
        P.ERRORS.TAB_ERROR,
        "无法打开离线说明页：" + errorText(err)
      );
    }
  }
  return openAppTab(origin, U.lookupUrl(origin, word, trim), settings);
}

async function handleAppOpen() {
  const settings = await activeSettings();
  const origin = U.normalizeOrigin(settings.serverOrigin);
  if (!origin) return P.error(P.ERRORS.INVALID_SERVER, "本地服务地址无效");
  return openAppTab(origin, origin + "/", settings);
}

async function handleHealth(message) {
  const settings = await activeSettings();
  const override =
    message && message.serverOrigin
      ? U.normalizeOrigin(message.serverOrigin)
      : null;
  const origin = override || U.normalizeOrigin(settings.serverOrigin);
  if (!origin) {
    return P.ok({
      reachable: false,
      code: P.ERRORS.INVALID_SERVER,
      error: "本地服务地址无效",
    });
  }
  const started = Date.now();
  let network;
  try {
    network = await fetchJson(
      U.apiUrl(origin, "/api/network"),
      P.TIMEOUTS.health
    );
  } catch (err) {
    const mapped = mapFetchError(err);
    return P.ok({
      reachable: false,
      latencyMs: Date.now() - started,
      code: mapped.error.code,
      error: mapped.error.message,
    });
  }

  const result = {
    reachable: true,
    latencyMs: Date.now() - started,
    mode: network && network.mode,
    origin: origin,
  };
  if (message && message.probePitch) {
    try {
      const pitch = await fetchJson(
        U.apiUrl(origin, "/api/pitch", { q: "テスト" }),
        P.TIMEOUTS.pitchProbe
      );
      result.pitchAvailable = !!(
        pitch &&
        pitch.available !== false &&
        Array.isArray(pitch.morphemes) &&
        pitch.morphemes.length
      );
      result.pitchChecked = true;
    } catch (err) {
      const mapped = mapFetchError(err);
      result.pitchAvailable = false;
      result.pitchChecked = true;
      result.pitchCode = mapped.error.code;
      result.pitchError = mapped.error.message;
    }
  }
  return P.ok(result);
}

async function handleMessage(message, sender) {
  switch (message.type) {
    case P.TYPES.PITCH_REQUEST:
      return handlePitch(message, sender);
    case P.TYPES.PEEK_REQUEST:
      return handlePeek(message, sender);
    case P.TYPES.LOOKUP_OPEN:
      return handleLookup(message, sender);
    case P.TYPES.APP_OPEN:
      return handleAppOpen();
    case P.TYPES.HEALTH_CHECK:
      return handleHealth(message);
    default:
      return P.error(P.ERRORS.INVALID_REQUEST, "未知消息类型");
  }
}

chrome.runtime.onMessage.addListener(function (message, sender, sendResponse) {
  if (!sender || sender.id !== chrome.runtime.id) return;
  if (
    !message ||
    message.v !== P.VERSION ||
    typeof message.type !== "string"
  ) {
    sendResponse(P.error(P.ERRORS.INVALID_REQUEST, "消息格式无效"));
    return;
  }

  if (message.type === P.TYPES.REQUEST_CANCEL) {
    const requestId = String(message.requestId || "");
    const record = controllers.get(requestId);
    if (record) {
      try {
        record.controller.abort();
      } catch (e) {
        /* ignore */
      }
      controllers.delete(requestId);
    }
    sendResponse(P.ok({ cancelled: !!record }));
    return;
  }

  handleMessage(message, sender).then(
    function (response) {
      sendResponse(response);
    },
    function (err) {
      sendResponse(
        P.error(P.ERRORS.NETWORK, "后台请求失败：" + errorText(err))
      );
    }
  );
  return true;
});

chrome.tabs.onRemoved.addListener(function (tabId) {
  getRememberedTabId().then(function (remembered) {
    if (remembered === tabId) forgetTabId();
  });
});

chrome.runtime.onInstalled.addListener(function () {
  try {
    chrome.storage.local.get(S.STORAGE_KEY, function (items) {
      if (chrome.runtime.lastError) return;
      if (items && items[S.STORAGE_KEY]) return;
      const data = {};
      data[S.STORAGE_KEY] = S.DEFAULTS;
      chrome.storage.local.set(data);
    });
  } catch (e) {
    /* storage unavailable */
  }
});
