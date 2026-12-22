(function () {
  "use strict";

  const P = self.TouitsuEdgeProtocol;
  const U = self.TouitsuEdgeUrls;
  const S = self.TouitsuEdgeSettings;

  const originInput = document.getElementById("server-origin");
  const btnTest = document.getElementById("btn-test");
  const btnSave = document.getElementById("btn-save");
  const btnApp = document.getElementById("btn-app");
  const btnReset = document.getElementById("btn-reset");
  const status = document.getElementById("status");
  const version = document.getElementById("version");

  const toggles = {
    selectionEnabled: document.getElementById("opt-selection"),
    capsuleEnabled: document.getElementById("opt-capsule"),
    reuseLookupTab: document.getElementById("opt-reuse"),
  };
  const pitchModeSelect = document.getElementById("opt-pitch-mode");
  const overlayThemeSelect = document.getElementById("opt-overlay-theme");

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
    originInput.value = settings.serverOrigin;
    Object.keys(toggles).forEach(function (key) {
      toggles[key].checked = !!settings[key];
    });
    if (pitchModeSelect) {
      pitchModeSelect.value = settings.pitchMode === "lemma" ? "lemma" : "inflected";
    }
    if (overlayThemeSelect) {
      overlayThemeSelect.value =
        settings.overlayTheme === "light" || settings.overlayTheme === "dark"
          ? settings.overlayTheme
          : "system";
    }
  }

  function showStatus(kind, text) {
    status.className = "status " + kind;
    status.textContent = text;
  }

  function hideStatus() {
    status.className = "status hidden";
    status.textContent = "";
  }

  function readForm() {
    const origin = U.normalizeOrigin(originInput.value);
    if (!origin) {
      showStatus(
        "error",
        "服务地址无效：仅支持 http://127.0.0.1:端口 或 http://localhost:端口。"
      );
      return null;
    }
    const next = {
      serverOrigin: origin,
      pitchMode: pitchModeSelect && pitchModeSelect.value === "lemma"
        ? "lemma"
        : "inflected",
      overlayTheme:
        overlayThemeSelect &&
        (overlayThemeSelect.value === "light" || overlayThemeSelect.value === "dark")
          ? overlayThemeSelect.value
          : "system",
    };
    Object.keys(toggles).forEach(function (key) {
      next[key] = !!toggles[key].checked;
    });
    return next;
  }

  async function loadSettings() {
    settings = await S.load();
    render();
  }

  btnSave.addEventListener("click", async function () {
    const next = readForm();
    if (!next) return;
    settings = await S.save(next);
    render();
    showStatus("ok", "已保存。已打开的页面会立即应用新的划词开关。");
  });

  btnTest.addEventListener("click", async function () {
    const next = readForm();
    if (!next) return;
    showStatus("warn", "正在测试连接…");
    const response = await send({
      v: P.VERSION,
      type: P.TYPES.HEALTH_CHECK,
      serverOrigin: next.serverOrigin,
      probePitch: true,
    });
    if (!response || !response.ok || !response.data) {
      showStatus("error", "后台 Service Worker 未响应，请重试或重新加载扩展。");
      return;
    }
    const data = response.data;
    if (!data.reachable) {
      showStatus(
        "error",
        "连接失败：" +
          (data.error ||
            "请先运行 start.bat 或 python -m touitsu serve。")
      );
      return;
    }
    const bits = ["连接成功"];
    if (data.mode) bits.push("模式 " + data.mode);
    if (typeof data.latencyMs === "number") {
      bits.push(Math.max(0, data.latencyMs) + " ms");
    }
    if (data.pitchChecked) {
      if (data.pitchAvailable) {
        bits.push("UniDic 音调可用");
      } else if (data.pitchCode === P.ERRORS.FORBIDDEN) {
        bits.push(
          "但 /api/pitch 被本地服务拒绝（403）：请确认插件通过后台请求；详见 docs/api.md"
        );
      } else {
        bits.push(
          "但音调不可用（" +
            (data.pitchError || "UniDic 未安装或未配置") +
            "），仅保留查词按钮"
        );
      }
    }
    showStatus(data.pitchAvailable || !data.pitchChecked ? "ok" : "warn", bits.join("；"));
  });

  btnApp.addEventListener("click", async function () {
    const response = await send({
      v: P.VERSION,
      type: P.TYPES.APP_OPEN,
    });
    if (!response || !response.ok) {
      showStatus(
        "error",
        (response && response.error && response.error.message) ||
          "无法打开词典应用"
      );
    }
  });

  btnReset.addEventListener("click", async function () {
    settings = await S.save(S.DEFAULTS);
    render();
    hideStatus();
    showStatus("ok", "已恢复默认设置。");
  });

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
})();
