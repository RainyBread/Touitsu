/* Touitsu selection overlay for arbitrary pages.
 *
 * Mirrors the in-app selection stack (web/app.js:611-1104):
 *   bubble -> /api/pitch capsule -> expandable token ribbon -> /api/peek
 * The UI lives in a closed shadow root so page CSS cannot reach it, all
 * network calls go through the background service worker, and the actual
 * lookup opens the local Touitsu app in a dedicated tab. */
(function () {
  "use strict";

  if (window.__touitsuEdgeOverlay) return;
  window.__touitsuEdgeOverlay = true;

  /* The Touitsu app already owns this feature. */
  if (
    document.getElementById("sel-pop") &&
    document.getElementById("sel-reading") &&
    document.getElementById("sel-bubble")
  ) {
    return;
  }

  var P = self.TouitsuEdgeProtocol;
  var S = self.TouitsuEdgeSettings;
  var PITCH = self.TouitsuPitch;
  var STATE = self.TouitsuState;
  var Position = self.TouitsuEdgePosition;

  if (!P || !S || !PITCH || !STATE || !Position) return;

  var HOST_TAG = "touitsu-sel-root";
  var settings = S.normalizeSettings(S.DEFAULTS);
  var host = null;
  var root = null;
  var pop = null;
  var peekEl = null;
  var readingEl = null;
  var bubbleEl = null;
  var toastEl = null;

  var bubbleVisible = false;
  var bubbleText = "";
  var selRect = null;
  var lastMouse = { x: 0, y: 0 };

  var readSeq = 0;
  var lastMorphemes = null;
  var settingsSave = Promise.resolve();
  var peekSeq = 0;
  var activePitchId = null;
  var activePeekId = null;
  var reqCounter = 0;
  var toastTimer = null;

  var peekReturn = null;
  var peekWord = "";
  var peekFullWord = "";
  var peekReading = "";
  var peekAccent = null;

  function make(tag, className, text) {
    var node = document.createElement(tag);
    if (className) node.className = className;
    if (text != null) node.textContent = text;
    return node;
  }

  function nextRequestId() {
    reqCounter += 1;
    return "e" + Date.now().toString(36) + "-" + reqCounter.toString(36);
  }

  function send(message, timeoutMs) {
    return new Promise(function (resolve) {
      var settled = false;
      var timer = null;
      function finish(response) {
        if (settled) return;
        settled = true;
        if (timer) clearTimeout(timer);
        resolve(response);
      }
      if (timeoutMs) {
        timer = setTimeout(function () {
          finish(P.error(P.ERRORS.TIMEOUT, "后台响应超时"));
        }, timeoutMs);
      }
      try {
        chrome.runtime.sendMessage(message, function (response) {
          var lastError = chrome.runtime.lastError;
          if (lastError) {
            finish(
              P.error(
                P.ERRORS.EXTENSION_RELOADED,
                lastError.message || "扩展已重新加载，请刷新页面"
              )
            );
            return;
          }
          finish(response || P.error(P.ERRORS.NETWORK, "后台无响应"));
        });
      } catch (err) {
        finish(
          P.error(
            P.ERRORS.EXTENSION_RELOADED,
            (err && err.message) || "扩展已重新加载，请刷新页面"
          )
        );
      }
    });
  }

  function sendCancel(requestId) {
    if (!requestId) return;
    try {
      chrome.runtime.sendMessage(
        {
          v: P.VERSION,
          type: P.TYPES.REQUEST_CANCEL,
          requestId: requestId,
        },
        function () {
          void chrome.runtime.lastError;
        }
      );
    } catch (e) {
      /* The extension is reloading; nothing to cancel. */
    }
  }

  function showToast(text) {
    if (!toastEl) return;
    toastEl.textContent = text;
    toastEl.classList.remove("hidden");
    clearTimeout(toastTimer);
    toastTimer = setTimeout(function () {
      toastEl.classList.add("hidden");
    }, 2200);
  }

  /* ---------- shadow host ---------- */

  function attachStyles() {
    var css = self.TouitsuOverlayCSS || "";
    if (!css) return;
    try {
      var sheet = new CSSStyleSheet();
      sheet.replaceSync(css);
      root.adoptedStyleSheets = [sheet];
    } catch (e) {
      var style = document.createElement("style");
      style.textContent = css;
      root.appendChild(style);
    }
  }

  function buildDom() {
    pop = make("div", "sel-pop hidden");
    peekEl = make("div", "sel-peek hidden");
    peekEl.tabIndex = -1;
    peekEl.setAttribute("role", "dialog");
    peekEl.setAttribute("aria-label", "词条预览");
    readingEl = make("div", "sel-reading hidden");
    bubbleEl = make("button", "sel-bubble");
    bubbleEl.type = "button";
    pop.append(peekEl, readingEl, bubbleEl);
    applyOverlayTheme();
    toastEl = make("div", "sel-toast hidden");
    toastEl.setAttribute("role", "status");
    toastEl.setAttribute("aria-live", "polite");
    root.append(pop, toastEl);

    readingEl.addEventListener("mousedown", function (e) {
      e.preventDefault();
    });
    readingEl.addEventListener("click", function (e) {
      if (
        e.target.closest &&
        e.target.closest(
          ".sel-reading-label, .sel-ribbon, .sel-token, .sel-connector"
        )
      ) {
        return;
      }
      toggleRibbon();
    });
    bubbleEl.addEventListener("click", function (e) {
      e.stopPropagation();
      var word = bubbleText;
      hideBubble();
      openLookup(word, true);
    });
  }

  function applyOverlayTheme() {
    if (!pop) return;
    var theme =
      settings && typeof settings.overlayTheme === "string"
        ? settings.overlayTheme
        : "system";
    if (theme === "light" || theme === "dark") {
      pop.dataset.theme = theme;
    } else {
      delete pop.dataset.theme;
    }
  }

  function ensureOverlay() {
    if (host && host.isConnected) return;
    if (!host) {
      host = document.createElement(HOST_TAG);
      var style = host.style;
      style.setProperty("position", "fixed", "important");
      style.setProperty("left", "0", "important");
      style.setProperty("top", "0", "important");
      style.setProperty("width", "0", "important");
      style.setProperty("height", "0", "important");
      style.setProperty("z-index", "2147483647", "important");
      style.setProperty("pointer-events", "none", "important");
      style.setProperty("overflow", "visible", "important");
      style.setProperty("transform", "none", "important");
      style.setProperty("display", "block", "important");
      root = host.attachShadow({ mode: "closed" });
      attachStyles();
      buildDom();
    }
    (document.documentElement || document.body).appendChild(host);
  }

  /* ---------- selection detection ---------- */

  function eventInOverlay(e) {
    if (!host) return false;
    if (e.target === host) return true;
    if (typeof e.composedPath === "function") {
      return e.composedPath().indexOf(host) >= 0;
    }
    return false;
  }

  function closestEditable(node) {
    var el = node;
    if (el && el.nodeType !== 1) el = el.parentElement;
    while (el) {
      if (el.isContentEditable) return true;
      var tag = el.tagName;
      if (tag === "INPUT" || tag === "TEXTAREA" || tag === "SELECT") {
        return true;
      }
      el = el.parentElement;
    }
    return false;
  }

  function selectionInEditable(sel) {
    if (!sel || !sel.rangeCount) return false;
    return (
      closestEditable(sel.anchorNode) || closestEditable(sel.focusNode)
    );
  }

  /* composedPath pierces open shadow roots; the retargeted event target
   * alone would miss an editor inside a page component. */
  function eventPathHasEditable(e) {
    var path =
      typeof e.composedPath === "function" ? e.composedPath() : [e.target];
    for (var i = 0; i < path.length; i++) {
      if (closestEditable(path[i])) return true;
    }
    return false;
  }

  function selectionRect(sel) {
    if (sel && sel.rangeCount) {
      var range = sel.getRangeAt(0);
      var rect = range.getBoundingClientRect();
      if (rect && (rect.width || rect.height)) {
        return {
          left: rect.left,
          top: rect.top,
          right: rect.right,
          bottom: rect.bottom,
          width: rect.width,
          height: rect.height,
        };
      }
    }
    return {
      left: lastMouse.x,
      top: lastMouse.y,
      right: lastMouse.x,
      bottom: lastMouse.y,
      width: 0,
      height: 0,
    };
  }

  function onMouseUp(e) {
    if (!settings.selectionEnabled) return;
    if (!e.isTrusted || e.button !== 0) return;
    if (eventInOverlay(e)) return;
    if (document.designMode === "on") {
      hideBubble();
      return;
    }
    if (eventPathHasEditable(e)) {
      hideBubble();
      return;
    }
    lastMouse = { x: e.clientX, y: e.clientY };
    setTimeout(function () {
      var sel = window.getSelection ? window.getSelection() : null;
      if (selectionInEditable(sel)) {
        hideBubble();
        return;
      }
      var text = sel ? String(sel) : "";
      var cleaned = STATE.cleanSelection(text);
      if (cleaned) showBubble(cleaned, selectionRect(sel));
      else hideBubble();
    }, 0);
  }

  /* ---------- positioning ---------- */

  function position() {
    if (!pop || !selRect || pop.classList.contains("hidden")) return;
    if (peekEl) peekEl.style.maxHeight = "";
    var size = { width: pop.offsetWidth, height: pop.offsetHeight };
    var viewport = { width: window.innerWidth, height: window.innerHeight };
    var next = Position.computePosition(selRect, size, viewport, 8);
    if (
      next.maxHeight != null &&
      peekEl &&
      !peekEl.classList.contains("hidden")
    ) {
      // Cap only the Peek body so the capsule/bubble stay visible while the
      // preview scrolls; this keeps the whole stack clear of the selection.
      var peekH = peekEl.offsetHeight;
      var otherH = Math.max(0, size.height - peekH);
      var peekCap = Math.max(48, Math.floor(next.maxHeight - otherH));
      peekEl.style.maxHeight = peekCap + "px";
      size = { width: pop.offsetWidth, height: pop.offsetHeight };
      next = Position.computePosition(selRect, size, viewport, 8);
    }
    pop.style.left = next.left + "px";
    pop.style.top = next.top + "px";
  }

  function schedulePosition() {
    if (typeof requestAnimationFrame === "function") {
      requestAnimationFrame(position);
    } else {
      setTimeout(position, 0);
    }
  }

  /* ---------- capsule / ribbon ---------- */

  function clearPeek() {
    peekSeq += 1;
    if (activePeekId) {
      sendCancel(activePeekId);
      activePeekId = null;
    }
    if (peekEl) {
      peekEl.classList.add("hidden");
      peekEl.textContent = "";
    }
    peekReturn = null;
    peekWord = "";
    peekFullWord = "";
    peekReading = "";
    peekAccent = null;
  }

  function hidePeek() {
    var back = peekReturn;
    clearPeek();
    if (back && back.isConnected) {
      try {
        back.focus({ preventScroll: true });
      } catch (e) {
        /* ignore */
      }
    }
    schedulePosition();
  }

  function clearReading() {
    readSeq += 1;
    if (activePitchId) {
      sendCancel(activePitchId);
      activePitchId = null;
    }
    clearPeek();
    lastMorphemes = null;
    if (readingEl) {
      readingEl.textContent = "";
      readingEl.classList.remove("expanded");
      readingEl.classList.add("hidden");
    }
  }

  function fillPitch(node, reading, accent, showNumber) {
    var segments =
      typeof PITCH.accentSegments === "function"
        ? PITCH.accentSegments(reading, accent)
        : [];
    if (!segments.length) {
      node.textContent =
        reading +
        (accent != null && showNumber !== false ? "[" + accent + "]" : "");
      return;
    }
    segments.forEach(function (segment) {
      if (!segment.hit) {
        node.appendChild(document.createTextNode(segment.text));
        return;
      }
      var mark = make("span", "pitch-hit", segment.text);
      node.appendChild(mark);
    });
    if (accent != null && showNumber !== false) {
      node.appendChild(document.createTextNode("[" + accent + "]"));
    }
  }

  function fillLabel(node, parts, fallback) {
    var rich =
      Array.isArray(parts) &&
      parts.length > 0 &&
      parts.every(function (part) {
        return part && typeof part.reading === "string";
      });
    if (!rich || typeof PITCH.accentSegments !== "function") {
      node.textContent = fallback;
      return;
    }
    parts.forEach(function (part, index) {
      if (index) node.appendChild(document.createTextNode("　"));
      fillPitch(node, part.reading, part.accent);
    });
  }

  function makeSegment(segment) {
    if (segment.punct) {
      return make("span", "sel-connector sel-punct", segment.surface || "");
    }
    if (!segment.content) {
      var connector = make("span", "sel-connector");
      if (segment.accent != null && segment.reading) {
        // Auxiliaries such as ます/なかっ/られる can carry the derived
        // nucleus; mark the red mora without repeating the number.
        var connectorReading = make("span", "tok-reading");
        fillPitch(
          connectorReading,
          segment.reading,
          segment.accent,
          false
        );
        connector.appendChild(connectorReading);
      } else {
        connector.textContent = segment.surface || segment.reading;
      }
      return connector;
    }
    var chip = document.createElement("button");
    chip.type = "button";
    chip.className = "sel-token" + (segment.inflected ? " inflected" : "");
    chip.dataset.word = segment.word;
    var reading =
      (segment.reading || segment.surface) +
      (segment.accent != null ? "[" + segment.accent + "]" : "");
    var showSurface = !!segment.surface && segment.surface !== segment.reading;
    if (showSurface) {
      chip.appendChild(make("span", "tok-surface", segment.surface));
    }
    var readingElNode = make("span", "tok-reading");
    if (segment.reading) {
      fillPitch(readingElNode, segment.reading, segment.accent);
    } else {
      readingElNode.textContent = reading;
    }
    chip.appendChild(readingElNode);
    if (segment.inflected) {
      chip.appendChild(make("span", "tok-badge", "活"));
    }
    var pos = [segment.pos1, segment.pos2 && segment.pos2 !== "*" ? segment.pos2 : ""]
      .filter(Boolean)
      .join("・");
    var ariaText = showSurface
      ? segment.surface + "・" + reading
      : reading;
    chip.setAttribute(
      "aria-label",
      ariaText + (pos ? "（" + pos + "）" : "") + "；点击预览"
    );
    chip.addEventListener("click", function (e) {
      e.stopPropagation();
      openPeek(segment, chip);
    });
    return chip;
  }

  function buildReading(morphemes, opts) {
    if (!readingEl) return false;
    var options = opts || {};
    var mode = settings.pitchMode === "lemma" ? "lemma" : "inflected";
    var hasInflected =
      typeof PITCH.labelPartsInflected === "function" &&
      typeof PITCH.inflectedSegments === "function";
    if (mode === "inflected" && !hasInflected) mode = "lemma";
    var parts = mode === "inflected"
      ? PITCH.labelPartsInflected(morphemes)
      : (typeof PITCH.labelParts === "function"
        ? PITCH.labelParts(morphemes)
        : []);
    var segments = mode === "inflected"
      ? PITCH.inflectedSegments(morphemes)
      : (typeof PITCH.tokenSegments === "function"
        ? PITCH.tokenSegments(morphemes)
        : []);
    var allContent = segments.filter(function (segment) {
      return segment.content;
    });
    var maxWords = PITCH.MAX_PITCH_WORDS || 50;
    var truncated = allContent.length > maxWords;
    var labelTextFn = typeof PITCH.labelText === "function"
      ? PITCH.labelText
      : function () { return ""; };
    var lemmaLabelFn = typeof PITCH.lemmaLabel === "function"
      ? PITCH.lemmaLabel
      : function () { return ""; };
    var baseLabel = parts.length
      ? labelTextFn(parts)
      : lemmaLabelFn(morphemes);
    var label = baseLabel + (truncated ? "…" : "");
    if (!label || !segments.length) return false;
    var wasExpanded = typeof options.expanded === "boolean"
      ? options.expanded
      : readingEl.classList.contains("expanded");
    lastMorphemes = morphemes;

    readingEl.textContent = "";
    readingEl.classList.remove("expanded");
    var button = make("button", "sel-reading-label");
    button.type = "button";
    button.id = "sel-reading-label";
    button.setAttribute("aria-expanded", "false");
    button.setAttribute("aria-controls", "sel-ribbon");
    var labelNode = make("span", "sel-label-text");
    fillLabel(labelNode, parts, label);
    if (truncated && parts.length) {
      labelNode.appendChild(document.createTextNode("…"));
    }
    var caret = make("span", "sel-label-caret", "⌄");
    caret.setAttribute("aria-hidden", "true");
    button.append(labelNode, caret);
    button.addEventListener("click", function (e) {
      e.stopPropagation();
      toggleRibbon();
    });

    var ribbon = make("div", "sel-ribbon hidden");
    ribbon.id = "sel-ribbon";
    ribbon.setAttribute("role", "toolbar");
    ribbon.setAttribute("aria-label", "句子的分词与读音");

    var head = make("div", "sel-ribbon-head");
    head.appendChild(make("span", "sel-ribbon-title", "音调"));
    var modeSeg = make("div", "seg sel-pitch-mode");
    modeSeg.setAttribute("role", "group");
    modeSeg.setAttribute("aria-label", "音调显示");
    [["lemma", "原形"], ["inflected", "变形"]].forEach(function (pair) {
      var value = pair[0];
      var modeText = pair[1];
      var modeButton = make("button", "", modeText);
      modeButton.type = "button";
      modeButton.dataset.pitchMode = value;
      modeButton.className = mode === value ? "on" : "";
      modeButton.setAttribute(
        "aria-pressed",
        mode === value ? "true" : "false"
      );
      modeButton.addEventListener("click", function (e) {
        e.stopPropagation();
        setPitchMode(value);
      });
      modeSeg.appendChild(modeButton);
    });
    head.appendChild(modeSeg);
    ribbon.appendChild(head);
    segments.forEach(function (segment) {
      ribbon.appendChild(makeSegment(segment));
    });
    readingEl.append(button, ribbon);
    readingEl.classList.remove("hidden");
    if (wasExpanded) {
      readingEl.classList.add("expanded");
      ribbon.classList.remove("hidden");
      button.setAttribute("aria-expanded", "true");
      if (options.focusMode) {
        var target = ribbon.querySelector(
          '[data-pitch-mode="' + options.focusMode + '"]'
        );
        if (target) {
          try {
            target.focus({ preventScroll: true });
          } catch (e) {
            /* ignore */
          }
        }
      }
    }
    return true;
  }

  function setPitchMode(mode) {
    if (mode !== "lemma" && mode !== "inflected") return;
    if (settings.pitchMode === mode) return;
    settings.pitchMode = mode;
    settingsSave = settingsSave.then(function () {
      return S.save({ pitchMode: mode });
    });
    clearPeek();
    if (lastMorphemes) {
      buildReading(lastMorphemes, { expanded: true, focusMode: mode });
      schedulePosition();
    }
  }

  function toggleRibbon(force) {
    if (!readingEl) return;
    var expanded =
      typeof force === "boolean"
        ? force
        : !readingEl.classList.contains("expanded");
    readingEl.classList.toggle("expanded", expanded);
    var ribbon = readingEl.querySelector(".sel-ribbon");
    if (ribbon) ribbon.classList.toggle("hidden", !expanded);
    var button = readingEl.querySelector(".sel-reading-label");
    if (button) {
      button.setAttribute("aria-expanded", expanded ? "true" : "false");
    }
    if (!expanded) clearPeek();
    schedulePosition();
  }

  function loadReading(text) {
    if (!readingEl) return;
    lastMorphemes = null;
    if (bubbleEl) bubbleEl.removeAttribute("title");
    var seq = readSeq;
    var requestId = nextRequestId();
    activePitchId = requestId;
    send(
      {
        v: P.VERSION,
        type: P.TYPES.PITCH_REQUEST,
        requestId: requestId,
        q: text,
      },
      P.TIMEOUTS.pitch + 1000
    ).then(function (response) {
      if (seq !== readSeq) return;
      activePitchId = null;
      if (!response || !response.ok) {
        if (bubbleEl) {
          bubbleEl.title =
            (response && response.error && response.error.message) ||
            "音调不可用：本地服务未连接或 UniDic 未配置";
        }
        return;
      }
      var data = response.data;
      if (!data || !Array.isArray(data.morphemes) || !data.morphemes.length) {
        if (bubbleEl) {
          bubbleEl.title = "音调不可用：请确认已安装并配置 UniDic";
        }
        return;
      }
      if (buildReading(data.morphemes)) schedulePosition();
    });
  }

  /* ---------- peek ---------- */

  function copyReading(text) {
    function fallback() {
      try {
        var area = document.createElement("textarea");
        area.value = text;
        area.style.position = "fixed";
        area.style.left = "-9999px";
        area.style.opacity = "0";
        document.documentElement.appendChild(area);
        area.select();
        var ok = document.execCommand("copy");
        area.remove();
        showToast(ok ? "已复制读音" : "复制失败");
      } catch (e) {
        showToast("复制失败");
      }
    }
    if (navigator.clipboard && navigator.clipboard.writeText) {
      navigator.clipboard.writeText(text).then(function () {
        showToast("已复制读音");
      }, fallback);
      return;
    }
    fallback();
  }

  function openLookup(word, trim) {
    if (!word) return;
    send(
      {
        v: P.VERSION,
        type: P.TYPES.LOOKUP_OPEN,
        requestId: nextRequestId(),
        word: word,
        trim: !!trim,
      },
      8000
    ).then(function (response) {
      if (response && response.ok) return;
      var message =
        (response && response.error && response.error.message) ||
        "无法打开查词页";
      showToast(message);
    });
  }

  function renderPeek(view) {
    if (!peekEl) return;
    peekEl.textContent = "";
    peekEl.tabIndex = -1;
    var results = view.results || [];
    var selected =
      results.find(function (item) {
        return item.dict_id === view.selectedId;
      }) ||
      results[0] ||
      null;
    var data = view.data;
    var found = !!(selected || (data && data.found));
    var wordText =
      (selected && selected.key) || (data && data.key) || view.word;

    var head = make("div", "sel-peek-head");
    head.appendChild(make("span", "sel-peek-word", wordText));
    var close = make("button", "sel-peek-close", "×");
    close.type = "button";
    close.title = "关闭预览";
    close.setAttribute("aria-label", "关闭预览");
    close.addEventListener("click", function (e) {
      e.stopPropagation();
      hidePeek();
    });
    head.appendChild(close);
    peekEl.appendChild(head);

    if (view.reading) {
      peekEl.appendChild(
        make(
          "div",
          "sel-peek-reading",
          view.reading + (view.accent != null ? "[" + view.accent + "]" : "")
        )
      );
    }

    if (view.loading) {
      peekEl.appendChild(make("div", "sel-peek-text", "载入预览…"));
      peekEl.classList.remove("hidden");
      return;
    }

    if (view.error) {
      peekFullWord = view.lookup || view.word;
      peekEl.appendChild(
        make("div", "sel-peek-text sel-peek-error", "预览失败：" + view.error)
      );
      var retryActions = make("div", "sel-peek-actions");
      var retry = make("button", "primary-btn", "重试");
      retry.type = "button";
      retry.addEventListener("click", function (e) {
        e.stopPropagation();
        openPeek(
          {
            word: view.word,
            lookup: view.lookup,
            reading: view.reading,
            accent: view.accent,
            content: true,
          },
          peekReturn
        );
      });
      retryActions.appendChild(retry);
      var openAnyway = make("button", "link-btn", "直接查询");
      openAnyway.type = "button";
      openAnyway.addEventListener("click", function (e) {
        e.stopPropagation();
        hideBubble();
        openLookup(view.lookup || view.word, false);
      });
      retryActions.appendChild(openAnyway);
      peekEl.appendChild(retryActions);
      peekEl.classList.remove("hidden");
      schedulePosition();
      return;
    }

    if (!found) {
      peekFullWord = view.lookup || view.word;
      peekEl.appendChild(
        make(
          "div",
          "sel-peek-text",
          "未在已启用词典中找到「" + view.word + "」。"
        )
      );
    } else {
      peekFullWord = (selected && selected.key) || view.word;
      peekEl.appendChild(
        make(
          "div",
          "sel-peek-text",
          (selected && selected.snippet) ||
            (data && data.snippet) ||
            "（无预览文本）"
        )
      );
      var meta = make("div", "sel-peek-meta");
      if (results.length > 1) {
        var pick = document.createElement("select");
        pick.className = "sel-peek-dict";
        pick.setAttribute("aria-label", "选择预览词典");
        results.forEach(function (item) {
          var option = document.createElement("option");
          option.value = item.dict_id;
          option.textContent = (item.dict_name || "").trim();
          pick.appendChild(option);
        });
        if (selected) pick.value = selected.dict_id;
        pick.addEventListener("change", function () {
          var chosen = results.find(function (item) {
            return item.dict_id === pick.value;
          });
          if (!chosen) return;
          view.selectedId = chosen.dict_id;
          peekFullWord = chosen.key || view.word;
          var wordNode = peekEl.querySelector(".sel-peek-word");
          if (wordNode) wordNode.textContent = chosen.key || view.word;
          var textNode = peekEl.querySelector(".sel-peek-text");
          if (textNode) {
            textNode.textContent = chosen.snippet || "（无预览文本）";
          }
          schedulePosition();
        });
        meta.appendChild(pick);
      } else if (selected) {
        meta.textContent = (selected.dict_name || "").trim();
      } else if (data) {
        meta.textContent = (data.dict_name || "").trim();
      }
      peekEl.appendChild(meta);
    }

    var actions = make("div", "sel-peek-actions");
    var open = make("button", "primary-btn", found ? "打开完整词条" : "直接查询");
    open.type = "button";
    open.addEventListener("click", function (e) {
      e.stopPropagation();
      var word = peekFullWord || peekWord;
      hideBubble();
      openLookup(word, false);
    });
    actions.appendChild(open);
    if (view.reading) {
      var copy = make("button", "link-btn", "复制读音");
      copy.type = "button";
      copy.addEventListener("click", function (e) {
        e.stopPropagation();
        copyReading(
          view.reading +
            (view.accent != null ? "[" + view.accent + "]" : "")
        );
      });
      actions.appendChild(copy);
    }
    peekEl.appendChild(actions);
    peekEl.classList.remove("hidden");
  }

  function openPeek(segment, chip) {
    if (!peekEl || !segment || !segment.word) return;
    clearPeek();
    var seq = peekSeq;
    peekWord = segment.word;
    peekFullWord = segment.lookup || segment.word;
    peekReading = segment.reading || "";
    peekAccent = segment.accent;
    peekReturn = chip || null;
    renderPeek({
      loading: true,
      word: segment.word,
      lookup: segment.lookup,
      reading: segment.reading,
      accent: segment.accent,
      data: null,
      results: [],
      selectedId: null,
    });
    schedulePosition();
    try {
      peekEl.focus({ preventScroll: true });
    } catch (e) {
      /* ignore */
    }
    var queries =
      typeof PITCH.peekQueries === "function"
        ? PITCH.peekQueries(segment)
        : [segment.lookup || segment.word, segment.word].filter(function (
            value,
            index,
            list
          ) {
            return value && list.indexOf(value) === index;
          });
    var queryIndex = 0;

    function requestNext() {
      if (seq !== peekSeq) return;
      var requestId = nextRequestId();
      activePeekId = requestId;
      send(
        {
          v: P.VERSION,
          type: P.TYPES.PEEK_REQUEST,
          requestId: requestId,
          q: queries[queryIndex],
        },
        P.TIMEOUTS.peek + 1000
      ).then(function (response) {
        if (seq !== peekSeq) return;
        activePeekId = null;
        var base = {
          loading: false,
          word: segment.word,
          lookup: segment.lookup,
          reading: segment.reading,
          accent: segment.accent,
        };
        if (!response || !response.ok) {
          base.error =
            response &&
            response.error &&
            response.error.code === P.ERRORS.TIMEOUT
              ? "预览加载超时：本地词典可能仍在建立索引或刚载入，请稍后重试。"
              : (response && response.error && response.error.message) ||
                "无法连接本地词典服务";
          base.data = null;
          base.results = [];
          base.selectedId = null;
          renderPeek(base);
          schedulePosition();
          return;
        }
        var data = response.data;
        if (data && data.found) {
          var results =
            Array.isArray(data.results) && data.results.length
              ? data.results
              : [data];
          base.data = data;
          base.results = results;
          base.selectedId =
            (data.default_dict_id) ||
            (results[0] && results[0].dict_id) ||
            null;
          renderPeek(base);
          schedulePosition();
          return;
        }
        // A successful miss may fall back to the surface-matched query; a
        // transport error above never does.
        if (queryIndex + 1 < queries.length) {
          queryIndex += 1;
          requestNext();
          return;
        }
        base.data = data;
        base.results = [];
        base.selectedId = null;
        renderPeek(base);
        schedulePosition();
      });
    }

    requestNext();
  }

  /* ---------- show / hide ---------- */

  function showBubble(text, rect) {
    ensureOverlay();
    selRect = rect || selectionRect(window.getSelection ? window.getSelection() : null);
    bubbleText = text;
    bubbleEl.textContent = "查 「" + text.slice(0, 12) + "」";
    bubbleEl.removeAttribute("title");
    clearReading();
    bubbleEl.classList.remove("hidden");
    pop.classList.remove("hidden");
    bubbleVisible = true;
    schedulePosition();
    if (settings.capsuleEnabled) loadReading(text);
  }

  function hideBubble() {
    if (!pop) return;
    pop.classList.add("hidden");
    if (bubbleEl) bubbleEl.classList.add("hidden");
    bubbleVisible = false;
    selRect = null;
    clearReading();
  }

  /* ---------- global events ---------- */

  document.addEventListener("mouseup", onMouseUp, true);

  document.addEventListener(
    "mousedown",
    function (e) {
      if (!bubbleVisible || eventInOverlay(e)) return;
      hideBubble();
    },
    true
  );

  document.addEventListener(
    "scroll",
    function (e) {
      if (!bubbleVisible || eventInOverlay(e)) return;
      hideBubble();
    },
    true
  );

  document.addEventListener(
    "keydown",
    function (e) {
      if (e.key !== "Escape" || !bubbleVisible) return;
      if (peekEl && !peekEl.classList.contains("hidden")) {
        hidePeek();
        e.preventDefault();
        e.stopPropagation();
        return;
      }
      if (readingEl && readingEl.classList.contains("expanded")) {
        toggleRibbon(false);
        e.preventDefault();
        e.stopPropagation();
        return;
      }
      hideBubble();
      e.preventDefault();
      e.stopPropagation();
    },
    true
  );

  window.addEventListener("popstate", hideBubble);
  window.addEventListener("hashchange", hideBubble);
  window.addEventListener("pageshow", hideBubble);
  window.addEventListener("resize", schedulePosition);

  try {
    chrome.storage.onChanged.addListener(function (changes, area) {
      if (area !== "local" || !changes[S.STORAGE_KEY]) return;
      var previous = settings;
      settings = S.normalizeSettings(changes[S.STORAGE_KEY].newValue);
      applyOverlayTheme();
      var modeChanged = previous.pitchMode !== settings.pitchMode;
      var originChanged = previous.serverOrigin !== settings.serverOrigin;
      if (!settings.selectionEnabled) {
        hideBubble();
        return;
      }
      if (!settings.capsuleEnabled) {
        clearReading();
        schedulePosition();
        return;
      }
      if (!bubbleVisible || !bubbleText) return;
      if (!modeChanged && !originChanged) {
        // The local 原形/变形 toggle already rebuilt from cached
        // morphemes. Avoid a second render that would drop focus.
        schedulePosition();
        return;
      }
      if (originChanged) lastMorphemes = null;
      var wasExpanded = !!(
        readingEl && readingEl.classList.contains("expanded")
      );
      if (
        lastMorphemes &&
        readingEl &&
        !readingEl.classList.contains("hidden")
      ) {
        buildReading(lastMorphemes, { expanded: wasExpanded });
        schedulePosition();
      } else {
        clearReading();
        loadReading(bubbleText);
      }
    });
  } catch (e) {
    /* storage events are optional */
  }

  S.load().then(function (loaded) {
    var previousMode = settings.pitchMode;
    settings = loaded;
    applyOverlayTheme();
    if (!settings.selectionEnabled) {
      hideBubble();
      return;
    }
    if (!settings.capsuleEnabled) {
      clearReading();
      schedulePosition();
      return;
    }
    if (
      bubbleVisible &&
      bubbleText &&
      previousMode !== settings.pitchMode &&
      lastMorphemes
    ) {
      var wasExpanded = !!(
        readingEl && readingEl.classList.contains("expanded")
      );
      buildReading(lastMorphemes, { expanded: wasExpanded });
      schedulePosition();
    }
  });
})();
