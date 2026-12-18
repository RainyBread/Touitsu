(function () {
  "use strict";

  const P = self.TouitsuEdgeProtocol;
  const S = self.TouitsuEdgeSettings;

  const dot = document.getElementById("status-dot");
  const statusText = document.getElementById("status-text");
  const statusDetail = document.getElementById("status-detail");
  const btnTest = document.getElementById("btn-test");
  const btnApp = document.getElementById("btn-app");
  const btnOptions = document.getElementById("btn-options");
  const btnOptionsFoot = document.getElementById("btn-options-foot");
  const version = document.getElementById("version");

  const toggles = {
    selectionEnabled: document.getElementById("opt-selection"),
    capsuleEnabled: document.getElementById("opt-capsule"),
    reuseLookupTab: document.getElementById("opt-reuse"),
  };

  let settings = S.normalizeSettings(S.DEFAULTS);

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

  function render() {
    Object.keys(toggles).forEach(function (key) {
      toggles[key].checked = !!settings[key];
    });
  }

  function setStatus(kind, text, detail) {
    dot.className = "dot " + kind;
    statusText.textContent = text;
    statusDetail.textContent = detail || "";
  }

  async function checkHealth() {
    setStatus("checking", "正在检测本地服务…", "");
    const response = await send({
      v: P.VERSION,
      type: P.TYPES.HEALTH_CHECK,
    });
    if (!response || !response.ok || !response.data) {
      setStatus(
        "offline",
        "无法检测本地服务",
        "后台 Service Worker 未响应，请刷新扩展或重试。"
      );
      return;
    }
    const data = response.data;
    if (data.reachable) {
      const bits = [];
      if (data.mode) bits.push("模式：" + data.mode);
      if (typeof data.latencyMs === "number") {
        bits.push(Math.max(0, data.latencyMs) + " ms");
      }
      if (data.origin) bits.push(data.origin);
      setStatus("ok", "已连接本地词典服务", bits.join(" · "));
      return;
    }
    setStatus(
      "offline",
      "未连接本地词典服务",
      data.error || "请先运行 start.bat 或 python -m touitsu serve。"
    );
  }

  async function loadSettings() {
    settings = await S.load();
    render();
  }

  Object.keys(toggles).forEach(function (key) {
    toggles[key].addEventListener("change", async function () {
      const patch = {};
      patch[key] = toggles[key].checked;
      settings = await S.save(patch);
      render();
    });
  });

  btnTest.addEventListener("click", checkHealth);

  btnApp.addEventListener("click", async function () {
    const response = await send({
      v: P.VERSION,
      type: P.TYPES.APP_OPEN,
    });
    if (response && response.ok) window.close();
    else if (response && response.error) {
      setStatus("offline", "无法打开词典应用", response.error.message);
    }
  });

  function openOptions() {
    chrome.runtime.openOptionsPage();
  }
  btnOptions.addEventListener("click", openOptions);
  if (btnOptionsFoot) btnOptionsFoot.addEventListener("click", openOptions);

  try {
    chrome.storage.onChanged.addListener(function (changes, area) {
      if (area !== "local" || !changes[S.STORAGE_KEY]) return;
      settings = S.normalizeSettings(changes[S.STORAGE_KEY].newValue);
      render();
    });
  } catch (e) {
    /* ignore */
  }

  version.textContent = chrome.runtime.getManifest().version;
  loadSettings();
  checkHealth();
})();
