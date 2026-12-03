(function () {
  "use strict";

  const P = self.TouitsuEdgeProtocol;
  const U = self.TouitsuEdgeUrls;

  const params = new URLSearchParams(location.search);
  const word = (params.get("q") || "").trim();
  const trim = params.get("trim") === "1";
  const serverParam = params.get("server") || "";
  const serverOrigin = U.normalizeOrigin(serverParam) || "";

  const wordEl = document.getElementById("word");
  const serverEl = document.getElementById("server");
  const btnRetry = document.getElementById("btn-retry");
  const btnOptions = document.getElementById("btn-options");
  const status = document.getElementById("status");

  wordEl.textContent = word || "（未指定）";
  if (serverOrigin) serverEl.textContent = serverOrigin;
  // Show the current saved origin (the query parameter may predate a
  // settings change); the retry path also uses saved settings.
  if (self.TouitsuEdgeSettings) {
    self.TouitsuEdgeSettings.load().then(function (loaded) {
      serverEl.textContent = loaded.serverOrigin;
    });
  }

  function send(message) {
    return new Promise(function (resolve) {
      try {
        chrome.runtime.sendMessage(message, function (response) {
          if (chrome.runtime.lastError) {
            resolve(null);
            return;
          }
          resolve(response || null);
        });
      } catch (e) {
        resolve(null);
      }
    });
  }

  function show(text, ok) {
    status.textContent = text;
    status.className = "status" + (ok ? " ok" : "");
  }

  btnRetry.addEventListener("click", async function () {
    if (!word) {
      show("没有可查询的文本，请回到原网页重新划词。", false);
      return;
    }
    btnRetry.disabled = true;
    show("正在重新连接…", true);
    // Use the saved settings (not the possibly stale query parameter) so a
    // port fixed in the options page is picked up on retry.
    const health = await send({
      v: P.VERSION,
      type: P.TYPES.HEALTH_CHECK,
    });
    if (!health || !health.ok || !health.data || !health.data.reachable) {
      btnRetry.disabled = false;
      show(
        "仍无法连接本地服务。" +
          ((health && health.data && health.data.error) ||
            "请确认服务已启动且端口正确。"),
        false
      );
      return;
    }
    const response = await send({
      v: P.VERSION,
      type: P.TYPES.LOOKUP_OPEN,
      requestId: "offline-" + Date.now().toString(36),
      word: word,
      trim: trim,
    });
    btnRetry.disabled = false;
    if (response && response.ok) {
      show("已打开查词页。", true);
    } else {
      show(
        (response && response.error && response.error.message) ||
          "无法打开查词页。",
        false
      );
    }
  });

  btnOptions.addEventListener("click", function () {
    chrome.runtime.openOptionsPage();
  });
})();
