const state = {
  dicts: [],
  tagRegistry: {},
  ui: loadUI(),
  anchor: null,
  libSelection: new Set(),
  libFilter: "",
  shelfCollapsed: {},
  addPreview: null,
  addFolder: "",
  history: TouitsuHistory.empty(),
  trail: TouitsuTrail.empty(),
  batches: [],
  batchMisses: new Set(),
  recommend: {
    ready: false, data: null, loading: false, building: false,
    stale: false, error: "", job: null, seq: 0, pollSeq: 0, autoTried: false,
  },
  recommendOpen: true,
  recommendPeek: {
    seq: 0, abort: null, word: "", data: null, results: [], selectedId: null,
    anchor: null, hideTimer: null, showTimer: null, timeoutTimer: null,
    error: "", fullWord: "",
  },
  explore: {
    open: false, rows: [], total: 0, types: {}, offset: 0, limit: 12,
    page: 0, type: "", q: "", loading: false, error: "", live: false,
    seq: 0, abort: null,
    returnFocus: null, searchTimer: null, scrollTop: 0,
  },
  results: [],
  lastResultData: null,
  resultLimit: 40,
  lastQuery: "",
  searchAbort: null,
  suggestAbort: null,
  isComposing: false,
  suggestAutoCollapsed: false,
  suggestPaused: false,
  sideIndexKey: "",
  contentStatus: [],
  contentJobId: null,
  corpusStatus: { built: false, words: 0, source: "" },
  compactSuppressUntil: 0,
  sideIndexJumpUntil: 0,
  compactDeltaSeen: 0,
  compactExpandedH: -1,
};
const $ = (sel) => document.querySelector(sel);
try {
  state.shelfCollapsed = JSON.parse(localStorage.getItem("touitsu.shelves.v1") || "{}") || {};
} catch {}
function saveShelfState() {
  localStorage.setItem("touitsu.shelves.v1", JSON.stringify(state.shelfCollapsed || {}));
}

function resolveTheme() {
  const mode = state.ui.themeMode || "system";
  if (mode === "dark") return "dark";
  if (mode === "light") return "light";
  return window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches
    ? "dark" : "light";
}
function applyTheme() {
  const resolved = resolveTheme();
  state.ui.theme = resolved;
  const dark = resolved === "dark";
  document.documentElement.dataset.theme = dark ? "dark" : "";
  document.documentElement.dataset.themeMode = state.ui.themeMode || "system";
  const b = $("#btn-theme");
  if (b) {
    b.classList.toggle("on", dark);
    b.setAttribute("aria-checked", dark ? "true" : "false");
    b.setAttribute("aria-label", dark ? "当前深色，切换到浅色" : "当前浅色，切换到深色");
    b.title = dark ? "当前深色，点击切换到浅色" : "当前浅色，点击切换到深色";
    b.querySelector(".theme-switch-icon").textContent = dark ? "☾" : "☀";
  }
}
if (window.matchMedia) {
  const mq = window.matchMedia("(prefers-color-scheme: dark)");
  const onChange = () => { if ((state.ui.themeMode || "system") === "system") applyTheme(); };
  if (mq.addEventListener) mq.addEventListener("change", onChange);
  else if (mq.addListener) mq.addListener(onChange);
}

function loadUI() {
  const raw = localStorage.getItem("touitsu.ui.v1");
  if (!raw) {
    const d = TouitsuState.defaults();
    d.theme = window.matchMedia && window.matchMedia("(prefers-color-scheme: dark)").matches ? "dark" : "light";
    return d;
  }
  try {
    return TouitsuState.normalizeState(JSON.parse(raw));
  } catch {
    return TouitsuState.defaults();
  }
}
function saveUI() {
  localStorage.setItem("touitsu.ui.v1", JSON.stringify(state.ui));
}
function allTagIds() {
  return TouitsuTags.sortedTags(state.tagRegistry);
}
function applyChipColor(el, internal) {
  const d = TouitsuTags.displayTag(internal, state.tagRegistry);
  el.style.setProperty("--chip-color", d.color);
  el.style.setProperty("--chip-bg", d.bg);
  return d;
}
function rerunIfQuery() {
  const q = $("#query").value.trim();
  if (q) doSearch(q, { record: false, keepScroll: true });
}

function activeFilterCount() {
  let n = state.ui.selectedTags.length;
  if (state.ui.matchMode && state.ui.matchMode !== "full") n += 1;
  if (state.ui.group || state.ui.dictFilter) n += 1;
  if (state.ui.useDeinflect === false) n += 1;
  return n;
}
function updateFilterToggleBadge() {
  const btn = $("#btn-advanced");
  if (!btn) return;
  const count = activeFilterCount();
  const open = !$("#advanced").classList.contains("hidden");
  btn.textContent = count > 0 ? `筛选 (${count})` : "筛选";
  btn.setAttribute("aria-expanded", open ? "true" : "false");
  btn.classList.toggle("on", open || count > 0);
}
function advancedEffectiveOpen() {
  if (state.ui.advancedTouched && typeof state.ui.advancedOpen === "boolean") {
    return state.ui.advancedOpen;
  }
  return false;
}
function setAdvanced(open, opts = {}) {
  if (!opts.silent) {
    state.ui.advancedTouched = true;
    state.ui.advancedOpen = !!open;
    saveUI();
  }
  $("#advanced").classList.toggle("hidden", !open);
  updateFilterToggleBadge();
}
function applyAdvancedPreference() {
  setAdvanced(advancedEffectiveOpen(), { silent: true });
}

function setTagSelectMode(mode) {
  state.ui.tagSelectMode = mode === "single" ? "single" : "multi";
  if (state.ui.tagSelectMode === "single" && state.ui.selectedTags.length > 1) {
    state.ui.selectedTags = [state.ui.selectedTags[0]];
  }
  saveUI();
  renderChips();
  renderTagSelectMode();
  renderSelectedBar();
  rerunIfQuery();
}
function renderTagSelectMode() {
  document.querySelectorAll("#tag-select-mode button").forEach((b) => {
    b.classList.toggle("on", b.dataset.mode === state.ui.tagSelectMode);
  });
  document.body.classList.toggle("tag-single", state.ui.tagSelectMode === "single");
}

function isInlineSuggest() { return !!state.ui.inlineSuggest; }
function applySuggestMode() {
  const box = $("#suggest");
  if (!box) return;
  if (isInlineSuggest()) {
    $("#suggest-slot").appendChild(box);
    box.classList.add("inline");
    $("#suggest-panel").classList.toggle("hidden", !$("#query").value.trim());
    $("#suggest-panel").classList.toggle("collapsed", !state.ui.suggestExpanded);
    $("#suggest-toggle").textContent = state.ui.suggestExpanded ? "收起" : "展开";
    $("#suggest-toggle").setAttribute("aria-expanded", state.ui.suggestExpanded ? "true" : "false");
  } else {
    $(".searchbar").appendChild(box);
    box.classList.remove("inline");
    $("#suggest-panel").classList.add("hidden");
  }
}
function showSuggestPanel(show) {
  if (!isInlineSuggest()) return;
  $("#suggest-panel").classList.toggle("hidden", !show);
}
function setSuggestExpanded(open, opts = {}) {
  state.suggestAutoCollapsed = false;
  if (opts.persist !== false) {
    state.ui.suggestExpanded = !!open;
    saveUI();
  }
  $("#suggest-panel").classList.toggle("collapsed", !open);
  $("#suggest-toggle").textContent = open ? "收起" : "展开";
  $("#suggest-toggle").setAttribute("aria-expanded", open ? "true" : "false");
  $("#query").setAttribute("aria-expanded", open && state.suggestItems.length ? "true" : "false");
  if (!open) {
    $("#suggest").classList.add("hidden");
  } else if (state.suggestItems.length) {
    $("#suggest").classList.remove("hidden");
  }
}
function collapseSuggestForResults() {
  if (!isInlineSuggest()) return;
  state.suggestPaused = false;
  state.suggestAutoCollapsed = true;
  $("#suggest-panel").classList.remove("hidden");
  $("#suggest-panel").classList.add("collapsed");
  $("#suggest").classList.add("hidden");
  $("#suggest-toggle").textContent = "展开";
  $("#suggest-toggle").setAttribute("aria-expanded", "false");
}
function setResultsMuted(on) {
  if (!isInlineSuggest()) { $("#results").classList.remove("results-muted"); return; }
  $("#results").classList.toggle("results-muted", !!on);
}

function setConsoleCollapsed(on, opts = {}) {
  state.ui.consoleCollapsed = !!on;
  if (opts.persist !== false) saveUI();
  if (on) hideSuggest();
  document.body.classList.toggle("console-collapsed", !!on);
  const b = $("#btn-console");
  if (b) {
    b.textContent = on ? "展开控制台" : "收起控制台";
    b.setAttribute("aria-expanded", on ? "false" : "true");
    b.title = on ? "展开搜索控制台" : "收起搜索控制台";
  }
}
function initConsoleChrome() {
  const header = document.querySelector("header");
  const setHeaderVar = () => document.documentElement.style.setProperty(
    "--header-h", (header ? header.offsetHeight : 0) + "px"
  );
  setHeaderVar();
  if (window.ResizeObserver && header) new ResizeObserver(setHeaderVar).observe(header);
  window.addEventListener("resize", setHeaderVar);
  // Unified 2-state console: keep the console visible so status/selected-tags
  // are never hidden behind a second collapse toggle; #advanced starts quiet
  // and expands on demand via the single "筛选" button.
  setConsoleCollapsed(false, { persist: false });
  setAdvanced(false, { silent: true });
  const btnConsole = $("#btn-console");
  if (btnConsole) btnConsole.onclick = () => setConsoleCollapsed(!state.ui.consoleCollapsed);
  // Toggle compact state from a stable sentinel in normal flow. The previous
  // scrollY thresholds oscillated at the boundary: hiding console rows
  // changed the document height, scroll anchoring nudged scrollY back, and
  // the next scroll event expanded the console again. The sentinel's position
  // does not depend on the console's own height.
  const sentinel = $("#console-sentinel");
  const consoleEl = $("#search-console");
  let compactAdjusting = false;
  const applyCompact = (on) => {
    if (document.body.classList.contains("console-compact") === on) return;
    const headerH = header ? header.offsetHeight : 56;
    const beforeH = consoleEl ? consoleEl.offsetHeight : 0;
    const beforeY = window.scrollY || 0;
    // Refuse a known-unaffordable shrink before touching the class. Toggling
    // first and deciding afterwards clamps scrollY to the shorter document;
    // removing the class does not restore it, so on a short page each slow
    // wheel step would be applied and then completely reverted at the
    // boundary, leaving the page unable to move past it.
    if (on && state.compactDeltaSeen > 0) {
      const projectedMax = TouitsuCompact.newMaxAfter(
        document.documentElement.scrollHeight, window.innerHeight,
        state.compactDeltaSeen
      );
      if (!TouitsuCompact.allow({ scrollY: beforeY, newMax: projectedMax, headerH })) return;
    }
    document.body.classList.toggle("console-compact", on);
    const afterH = consoleEl ? consoleEl.offsetHeight : 0;
    const delta = beforeH - afterH;
    if (!delta) return;
    if (on && delta > 0) {
      state.compactDeltaSeen = delta;
      const newMax = document.documentElement.scrollHeight - window.innerHeight;
      if (!TouitsuCompact.allow({ scrollY: beforeY, newMax, headerH })) {
        document.body.classList.remove("console-compact");
        // The shrink may already have clamped scrollY. Restore the exact
        // pre-transition position before paint; otherwise the wheel step is
        // lost and the page stalls at the compact document's old maximum.
        if (window.scrollY !== beforeY) {
          window.scrollTo({ top: beforeY, behavior: "instant" });
        }
        compactAdjusting = true;
        requestAnimationFrame(() => { compactAdjusting = false; });
        return;
      }
    }
    compactAdjusting = true;
    requestAnimationFrame(() => { compactAdjusting = false; });
  };
  const syncCompact = () => {
    if (compactAdjusting) return;
    if ((state.compactSuppressUntil || 0) > performance.now()) return;
    if (state.ui.consoleCollapsed) {
      document.body.classList.remove("console-compact");
      return;
    }
    const headerH = header ? header.offsetHeight : 56;
    const top = sentinel ? sentinel.getBoundingClientRect().top : 0;
    const compact = document.body.classList.contains("console-compact");
    if (!compact && consoleEl) {
      // Rows (status, selection, advanced) change the expand/collapse gap.
      // Re-measure only when the expanded height actually changed.
      const h = consoleEl.offsetHeight;
      if (h !== state.compactExpandedH) {
        state.compactExpandedH = h;
        state.compactDeltaSeen = 0;
      }
    }
    // Enter at the sticky boundary, leave only near the actual top. This
    // prevents an enter/leave loop when the console height changes.
    if (!compact) applyCompact(top <= headerH + 1);
    else if (top > headerH + 100) applyCompact(false);
  };
  let compactRaf = 0;
  const scheduleCompact = () => {
    if (compactRaf) return;
    compactRaf = requestAnimationFrame(() => {
      compactRaf = 0;
      syncCompact();
    });
  };
  window.addEventListener("scroll", scheduleCompact, { passive: true });
  window.addEventListener("resize", () => {
    state.compactExpandedH = -1;
    scheduleCompact();
  });
  syncCompact();
}

/* ---- network mode / pairing / config ---- */
state.config = {
  ranking: { frequency: { enabled: false } },
  security: { allow_dictionary_scripts: false, allow_external_resources: false },
};
state.network = { mode: "localhost", pairing_required: false };
state.remote = false;
state.readOnly = false;
state.pendingCopies = new Map();
state.libSelectMode = false;
state.deleteIds = [];
state.dictPanelId = null;
state.dictDraftTags = new Set();
state.dictDraftGroups = "";
let copySeq = 0;

const _origFetch = window.fetch.bind(window);
window.fetch = (url, opts = {}) => {
  const method = (opts.method || "GET").toUpperCase();
  const u = typeof url === "string" ? url : (url.url || "");
  const isPair = u.startsWith("/api/pair");
  const isWrite = u.startsWith("/api/") && method !== "GET" && !isPair;
  if (isWrite && state.readOnly) {
    toast("只读模式：请先配对设备");
    return Promise.reject(new Error("readonly"));
  }
  // Once paired with a valid short-lived HttpOnly session, routine actions
  // (toggling dicts, exporting Anki, saving preferences) run without nag
  // popups. High-impact actions (delete/migrate/rotate/script compat) keep
  // their own explicit confirmation prompts at the call site.
  return _origFetch(url, opts).then((r) => {
    if (isWrite && r.status === 401) {
      state.readOnly = true;
      document.body.classList.add("readonly");
      renderPairBanner();
    }
    return r;
  });
};

async function loadConfig() {
  // Old versions stored the master token in localStorage; never keep it.
  localStorage.removeItem("touitsu.token");
  try { state.config = await (await _origFetch("/api/config")).json(); } catch {}
  try { state.network = await (await _origFetch("/api/network")).json(); } catch {}
  let paired = false;
  try {
    const st = await (await _origFetch("/api/pair/status")).json();
    paired = !!st.paired;
  } catch {}
  state.network.paired = paired;
  const h = location.hostname;
  state.remote = !["localhost", "127.0.0.1", "::1", ""].includes(h);
  state.readOnly = state.remote && state.network.pairing_required && !paired;
  if (state.config.search && ["row", "column"].includes(state.config.search.masonry_mode)) {
    state.ui.masonryMode = state.config.search.masonry_mode;
  }
  document.body.classList.toggle("readonly", state.readOnly);
  renderPairBanner();
  renderFreqToggle();
}
function renderPairBanner() {
  $("#pair-banner").classList.toggle("hidden", !state.readOnly);
}
function renderFreqToggle() {
  const cb = $("#freq-enabled");
  if (cb) cb.checked = !!(state.config.ranking && state.config.ranking.frequency.enabled);
}
function idleFetchFrequency(words, seq) {
  if (!(state.config.ranking && state.config.ranking.frequency.enabled)) return;
  const run = async () => {
    try {
      const qs = new URLSearchParams({ words: words.join("\n"), limit: "20" });
      const data = await (await _origFetch("/api/ranking/frequency?" + qs)).json();
      if (seq !== suggestSeq || $("#suggest").classList.contains("hidden")) return;
      const total = Number(data.total_enabled) || words.length || 1;
      if (!data.built) {
        document.querySelectorAll("#suggest .suggest-coverage").forEach((el) => {
          const text = el.querySelector(".cov-text");
          if (text) text.textContent = "收录度未建立";
        });
        return;
      }
      const byKey = new Map((data.items || []).map((it) => [it.headword, it]));
      const corpusWords = data.corpus && data.corpus.words ? data.corpus.words : 1;
      document.querySelectorAll("#suggest .suggest-row").forEach((row) => {
        const item = byKey.get(row.dataset.key);
        const cov = row.querySelector(".suggest-coverage");
        if (!cov) return;
        const corp = item && item.corpus_count
          ? TouitsuFrequency.corpus(item.corpus_count, item.corpus_rank, corpusWords)
          : null;
        const out = corp || TouitsuFrequency.coverage(item ? item.count : 0, total);
        const bar = cov.querySelector(".cov-fill");
        const text = cov.querySelector(".cov-text");
        if (bar) {
          bar.style.width = out.pct + "%";
          bar.className = "cov-fill cov-" + out.tier;
        }
        if (text) {
          text.textContent = out.text;
          text.title = corp
            ? "语料词频（用户导入；排名越低越常见）"
            : "收录度：已启用词典中包含该词头的数量；不是语料词频";
        }
      });
    } catch {}
  };
  // Defer until after the popup paints; the hot path never waits for this.
  setTimeout(run, 150);
}

function dictById(id) {
  return state.dicts.find((d) => d.id === id) || null;
}

function frameSecurity(dict) {
  const sec = (state.config && state.config.security) || {};
  const allowScripts = dict && dict.allow_scripts != null
    ? !!dict.allow_scripts
    : !!sec.allow_dictionary_scripts;
  return {
    strict: !allowScripts,
    allowExternal: state.network.mode === "off" ? false : !!sec.allow_external_resources,
    origin: location.origin,
  };
}

function buildFrameHtml(html, dict) {
  const opts = frameSecurity(dict);
  return TouitsuFrame.buildFrameDocument({
    html,
    strict: opts.strict,
    allowExternal: opts.allowExternal,
    origin: opts.origin,
    nonce: TouitsuFrame.makeNonce(),
  });
}

function copyFrame(frame) {
  const id = ++copySeq;
  state.pendingCopies.set(id, frame);
  frame.contentWindow.postMessage({ type: "copy-request", id }, "*");
  setTimeout(() => state.pendingCopies.delete(id), 3000);
}

function downloadBlob(blob, filename) {
  const url = URL.createObjectURL(blob);
  const a = document.createElement("a");
  a.href = url;
  a.download = filename || "touitsu-export";
  document.body.appendChild(a);
  a.click();
  a.remove();
  setTimeout(() => URL.revokeObjectURL(url), 1500);
}

async function exportAnki(items, dictId) {
  const body = {
    items: items
      .filter((x) => x && x.key && (x.dict_id || dictId))
      .map((x) => ({ dict_id: x.dict_id || dictId, key: x.key })),
    include_audio: !!state.ui.ankiAudio,
  };
  if (!body.items.length) { toast("没有可导出的词条"); return; }
  let r;
  try {
    r = await fetch("/api/export/anki", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
  } catch {
    toast("导出失败：网络错误");
    return;
  }
  if (!r.ok) {
    const data = await r.json().catch(() => ({}));
    toast(data.detail || "导出失败");
    return;
  }
  const blob = await r.blob();
  const disposition = r.headers.get("Content-Disposition") || "";
  const match = /filename="([^"]+)"/.exec(disposition);
  const filename = match ? match[1] : "touitsu-anki.csv";
  downloadBlob(blob, filename);
  const notes = r.headers.get("X-Touitsu-Notes");
  const audio = r.headers.get("X-Touitsu-Audio");
  const audioNote = audio && audio !== "0"
    ? `（音频 ${audio}）`
    : (body.include_audio ? "（所选词条没有可用音频，已按 CSV 导出）" : "");
  toast(`已导出 ${notes || body.items.length} 条 Anki 卡片${audioNote}`);
}

function clearContentIndexNote() {
  const note = $("#content-index-note");
  if (note) { note.classList.add("hidden"); note.innerHTML = ""; }
}

function renderContentIndexNote(missing) {
  const note = $("#content-index-note");
  if (!note) return;
  if (!missing || !missing.length) { clearContentIndexNote(); return; }
  note.innerHTML = "";
  const text = document.createElement("span");
  text.textContent = `正文索引未建立：${missing.slice(0, 3).map((m) => m.name).join("、")}`
    + (missing.length > 3 ? ` 等 ${missing.length} 部` : "");
  const btn = document.createElement("button");
  btn.className = "link-btn";
  btn.textContent = state.contentJobId ? "正在建立…" : "建立正文索引";
  btn.disabled = !!state.contentJobId;
  btn.onclick = () => buildContentIndexes(missing.map((m) => m.dict_id));
  note.append(text, btn);
  note.classList.remove("hidden");
}

async function buildContentIndexes(ids) {
  if (state.contentJobId) return;
  const q = $("#query").value.trim();
  const note = $("#content-index-note");
  let r;
  try {
    r = await fetch("/api/jobs/content", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ ids }),
    });
  } catch {
    toast("启动正文索引失败");
    return;
  }
  if (!r.ok) {
    toast((await r.json().catch(() => ({}))).detail || "启动正文索引失败");
    return;
  }
  const { job_id } = await r.json();
  state.contentJobId = job_id;
  if (note) {
    note.classList.remove("hidden");
    note.textContent = "正文索引：准备中…";
  }
  pollJob(job_id, (job) => {
    if (note) {
      note.textContent = `${job.phase || "正文索引处理中"} ${Math.round(job.percent || 0)}%`;
    }
  }, () => {
    state.contentJobId = null;
    toast("正文索引建立完成");
    if (q) doSearch(q, { record: false, keepScroll: true });
    else clearContentIndexNote();
  }, (job) => {
    state.contentJobId = null;
    if (note) {
      note.classList.remove("hidden");
      note.textContent = `正文索引：${job.error || "建立失败"}`;
    }
    toast(job.error || "正文索引建立失败");
  });
}

function writeClipboard(text, okMessage) {
  const ok = okMessage || "已复制释义";
  if (navigator.clipboard && navigator.clipboard.writeText) {
    navigator.clipboard.writeText(text).then(
      () => toast(ok),
      () => fallbackCopy(text, ok)
    );
  } else {
    fallbackCopy(text, ok);
  }
}
function fallbackCopy(text, okMessage) {
  const ta = document.createElement("textarea");
  ta.value = text;
  ta.style.position = "fixed";
  ta.style.opacity = "0";
  document.body.appendChild(ta);
  ta.select();
  try {
    document.execCommand("copy");
    toast(okMessage || "已复制释义");
  } catch {
    toast("复制失败");
  }
  ta.remove();
}

let audioEl = null;
function playAudio(url) {
  if (!audioEl) audioEl = new Audio();
  audioEl.src = url;
  audioEl.play().catch(() => toast("音频播放失败"));
}
function toast(msg, action) {
  const t = $("#toast");
  t.textContent = "";
  const text = document.createElement("span");
  text.textContent = msg;
  t.appendChild(text);
  let delay = 2200;
  if (action && action.label && typeof action.fn === "function") {
    delay = 4200;
    const btn = document.createElement("button");
    btn.className = "toast-action";
    btn.textContent = action.label;
    btn.onclick = () => {
      t.classList.add("hidden");
      action.fn();
    };
    t.appendChild(btn);
  }
  t.classList.remove("hidden");
  clearTimeout(t._timer);
  t._timer = setTimeout(() => t.classList.add("hidden"), delay);
}

let lastMouse = { x: 0, y: 0 };
document.addEventListener("mousemove", (e) => { lastMouse = { x: e.clientX, y: e.clientY }; });
let selRect = null;
let selReadSeq = 0;
let selReadAbort = null;
let selLabel = "";
let selMorphemes = null;
let selPeekSeq = 0;
let selPeekAbort = null;
let selPeekWord = "";
let selPeekFullWord = "";
let selPeekReading = "";
let selPeekAccent = null;
let selPeekReturn = null;
let selPeekView = null;

function selPopRoot() { return $("#sel-pop") || $("#sel-bubble"); }
function selReadingEl() { return $("#sel-reading"); }
function selPeekEl() { return $("#sel-peek"); }

function positionSelPop() {
  const pop = selPopRoot();
  if (!pop || !selRect || pop.classList.contains("hidden")) return;
  const pw = pop.offsetWidth, ph = pop.offsetHeight, margin = 8;
  const rect = selRect;
  let left = rect.left + rect.width / 2 - pw / 2;
  left = Math.max(margin, Math.min(left, window.innerWidth - pw - margin));
  const bottom = rect.bottom != null ? rect.bottom : rect.top + (rect.height || 0);
  let top = rect.top - ph - margin; // prefer above the selection
  if (top < margin) top = bottom + margin; // flip below on collision
  top = Math.max(margin, Math.min(top, window.innerHeight - ph - margin));
  pop.style.left = left + "px";
  pop.style.top = top + "px";
}

function clearSelPeek() {
  selPeekSeq += 1;
  if (selPeekAbort) { selPeekAbort.abort(); selPeekAbort = null; }
  const el = selPeekEl();
  if (el) { el.classList.add("hidden"); el.textContent = ""; }
  selPeekWord = "";
  selPeekFullWord = "";
  selPeekReading = "";
  selPeekAccent = null;
  selPeekReturn = null;
  selPeekView = null;
}

function hideSelPeek() {
  const back = selPeekReturn;
  clearSelPeek();
  if (back && document.contains(back)) {
    try { back.focus({ preventScroll: true }); } catch {}
  }
  positionSelPop();
}

function clearSelReading() {
  selReadSeq += 1;
  if (selReadAbort) { selReadAbort.abort(); selReadAbort = null; }
  clearSelPeek();
  selLabel = "";
  selMorphemes = null;
  const el = selReadingEl();
  if (el) {
    el.textContent = "";
    el.classList.remove("expanded");
    el.classList.add("hidden");
  }
}

function makeSelSegment(seg) {
  if (seg.punct) {
    const p = document.createElement("span");
    p.className = "sel-connector sel-punct";
    p.textContent = seg.surface || "";
    return p;
  }
  if (!seg.content) {
    const c = document.createElement("span");
    c.className = "sel-connector";
    if (seg.accent != null && seg.reading) {
      // Auxiliaries such as ます/なかっ/られる can carry the derived
      // nucleus. Keep the dim connector style but mark the red mora; the
      // numeric value stays in the capsule label to avoid clutter.
      const r = document.createElement("span");
      r.className = "tok-reading";
      fillPitchReading(r, seg.reading, seg.accent, false);
      c.appendChild(r);
    } else {
      c.textContent = seg.surface || seg.reading;
    }
    return c;
  }
  const b = document.createElement("button");
  b.type = "button";
  b.className = "sel-token" + (seg.inflected ? " inflected" : "");
  b.dataset.word = seg.word;
  const reading = (seg.reading || seg.surface) +
    (seg.accent != null ? "[" + seg.accent + "]" : "");
  const showSurface = !!seg.surface && seg.surface !== seg.reading;
  if (showSurface) {
    const s = document.createElement("span");
    s.className = "tok-surface";
    s.textContent = seg.surface;
    b.appendChild(s);
  }
  const r = document.createElement("span");
  r.className = "tok-reading";
  if (seg.reading) fillPitchReading(r, seg.reading, seg.accent);
  else r.textContent = reading;
  b.appendChild(r);
  if (seg.inflected) {
    const badge = document.createElement("span");
    badge.className = "tok-badge";
    badge.textContent = "活";
    b.appendChild(badge);
  }
  const pos = [seg.pos1, seg.pos2 && seg.pos2 !== "*" ? seg.pos2 : ""].filter(Boolean).join("・");
  const ariaText = showSurface
    ? (seg.surface + "・" + reading) : reading;
  b.setAttribute("aria-label", ariaText + (pos ? "（" + pos + "）" : "") + "；点击预览");
  b.onclick = (e) => { e.stopPropagation(); openSelPeek(seg, b); };
  return b;
}

/* Render "reading[accent]" with the accented mora as a red span
 * (0 = heiban = nothing red). Used by the collapsed capsule label and by
 * each expanded ribbon chip, so both views mark the same mora. */
function fillPitchReading(el, reading, accent, showNumber) {
  const segments = typeof TouitsuPitch.accentSegments === "function"
    ? TouitsuPitch.accentSegments(reading, accent) : [];
  if (!segments.length) {
    el.textContent = reading +
      (accent != null && showNumber !== false ? "[" + accent + "]" : "");
    return;
  }
  segments.forEach((seg) => {
    if (!seg.hit) {
      el.appendChild(document.createTextNode(seg.text));
      return;
    }
    const mark = document.createElement("span");
    mark.className = "pitch-hit";
    mark.textContent = seg.text;
    el.appendChild(mark);
  });
  if (accent != null && showNumber !== false) {
    el.appendChild(document.createTextNode("[" + accent + "]"));
  }
}

/* Rich label parts come from lib/pitch.js; if a stale copy of that lib is
 * served, fall back to the plain label so selection reading never
 * disappears. */
function fillSelLabelText(txt, parts, fallback) {
  const rich = Array.isArray(parts) && parts.length &&
    parts.every((p) => p && typeof p.reading === "string");
  if (!rich || typeof TouitsuPitch.accentSegments !== "function") {
    txt.textContent = fallback;
    return;
  }
  parts.forEach((part, idx) => {
    if (idx) txt.appendChild(document.createTextNode("　"));
    fillPitchReading(txt, part.reading, part.accent);
  });
}

function buildSelReading(morphemes, opts) {
  const el = selReadingEl();
  if (!el) return false;
  const options = opts || {};
  let mode = state.ui.pitchMode === "lemma" ? "lemma" : "inflected";
  const hasInflected = typeof TouitsuPitch.labelPartsInflected === "function" &&
    typeof TouitsuPitch.inflectedSegments === "function";
  if (mode === "inflected" && !hasInflected) mode = "lemma";
  const parts = mode === "inflected"
    ? TouitsuPitch.labelPartsInflected(morphemes)
    : (typeof TouitsuPitch.labelParts === "function"
      ? TouitsuPitch.labelParts(morphemes) : []);
  const segs = mode === "inflected"
    ? TouitsuPitch.inflectedSegments(morphemes)
    : (typeof TouitsuPitch.tokenSegments === "function"
      ? TouitsuPitch.tokenSegments(morphemes) : []);
  const allContent = segs.filter((s) => s.content);
  const maxWords = TouitsuPitch.MAX_PITCH_WORDS || 50;
  const truncated = allContent.length > maxWords;
  const labelTextFn = typeof TouitsuPitch.labelText === "function"
    ? TouitsuPitch.labelText : () => "";
  const lemmaLabelFn = typeof TouitsuPitch.lemmaLabel === "function"
    ? TouitsuPitch.lemmaLabel : () => "";
  const baseLabel = parts.length
    ? labelTextFn(parts)
    : lemmaLabelFn(morphemes);
  const label = baseLabel + (truncated ? "…" : "");
  if (!label || !segs.length) return false;
  const wasExpanded = typeof options.expanded === "boolean"
    ? options.expanded : el.classList.contains("expanded");
  selMorphemes = morphemes;
  selLabel = label;
  el.lang = "ja";
  el.textContent = "";
  el.classList.remove("expanded");
  const btn = document.createElement("button");
  btn.type = "button";
  btn.className = "sel-reading-label";
  btn.id = "sel-reading-label";
  btn.setAttribute("aria-expanded", "false");
  btn.setAttribute("aria-controls", "sel-ribbon");
  const txt = document.createElement("span");
  txt.className = "sel-label-text";
  fillSelLabelText(txt, parts, label);
  if (truncated && parts.length) txt.appendChild(document.createTextNode("…"));
  const caret = document.createElement("span");
  caret.className = "sel-label-caret";
  caret.setAttribute("aria-hidden", "true");
  caret.textContent = "⌄";
  btn.append(txt, caret);
  btn.onclick = (e) => { e.stopPropagation(); toggleSelRibbon(); };
  const ribbon = document.createElement("div");
  ribbon.id = "sel-ribbon";
  ribbon.className = "sel-ribbon hidden";
  ribbon.setAttribute("role", "toolbar");
  ribbon.setAttribute("aria-label", "句子的分词与读音");

  const head = document.createElement("div");
  head.className = "sel-ribbon-head";
  const title = document.createElement("span");
  title.className = "sel-ribbon-title";
  title.textContent = "音调";
  const modeSeg = document.createElement("div");
  modeSeg.className = "seg sel-pitch-mode";
  modeSeg.setAttribute("role", "group");
  modeSeg.setAttribute("aria-label", "音调显示");
  [["lemma", "原形"], ["inflected", "变形"]].forEach(([value, text]) => {
    const b = document.createElement("button");
    b.type = "button";
    b.dataset.pitchMode = value;
    b.textContent = text;
    b.className = mode === value ? "on" : "";
    b.setAttribute("aria-pressed", mode === value ? "true" : "false");
    b.onclick = (e) => { e.stopPropagation(); setPitchMode(value); };
    modeSeg.appendChild(b);
  });
  head.append(title, modeSeg);
  ribbon.appendChild(head);
  segs.forEach((s) => ribbon.appendChild(makeSelSegment(s)));

  el.append(btn, ribbon);
  el.classList.remove("hidden");
  if (wasExpanded) {
    el.classList.add("expanded");
    ribbon.classList.remove("hidden");
    btn.setAttribute("aria-expanded", "true");
    if (options.focusMode) {
      const target = ribbon.querySelector(
        '[data-pitch-mode="' + options.focusMode + '"]'
      );
      if (target) {
        try { target.focus({ preventScroll: true }); } catch {}
      }
    }
    positionSelPop();
  }
  return true;
}

function setPitchMode(mode) {
  if (mode !== "lemma" && mode !== "inflected") return;
  if (state.ui.pitchMode === mode) return;
  state.ui.pitchMode = mode;
  saveUI();
  clearSelPeek();
  if (selMorphemes) {
    buildSelReading(selMorphemes, { expanded: true, focusMode: mode });
  }
}

function toggleSelRibbon(force) {
  const el = selReadingEl();
  const ribbon = $("#sel-ribbon");
  if (!el || !ribbon) return;
  const expanded = typeof force === "boolean"
    ? force : !el.classList.contains("expanded");
  el.classList.toggle("expanded", expanded);
  ribbon.classList.toggle("hidden", !expanded);
  const btn = $("#sel-reading-label");
  if (btn) {
    btn.setAttribute("aria-expanded", expanded ? "true" : "false");
  }
  if (!expanded) clearSelPeek();
  positionSelPop();
}

function renderSelPeek(view) {
  const el = selPeekEl();
  if (!el) return;
  selPeekView = view;
  el.tabIndex = -1;
  el.textContent = "";
  const results = view.results || [];
  const selected = results.find((r) => r.dict_id === view.selectedId)
    || results[0] || null;
  const data = view.data;
  const found = !!(selected || (data && data.found));
  const wordText = (selected && selected.key) || (data && data.key) || view.word;
  const head = document.createElement("div");
  head.className = "sel-peek-head";
  const word = document.createElement("span");
  word.className = "sel-peek-word";
  word.lang = "ja";
  word.textContent = wordText;
  const close = document.createElement("button");
  close.type = "button";
  close.className = "sel-peek-close";
  close.textContent = "×";
  close.title = "关闭预览";
  close.setAttribute("aria-label", "关闭预览");
  close.onclick = (e) => { e.stopPropagation(); hideSelPeek(); };
  head.append(word, close);
  el.appendChild(head);
  if (view.reading) {
    const reading = document.createElement("div");
    reading.className = "sel-peek-reading";
    reading.textContent = view.reading +
      (view.accent != null ? "[" + view.accent + "]" : "");
    el.appendChild(reading);
  }
  if (view.loading) {
    const loading = document.createElement("div");
    loading.className = "sel-peek-text";
    loading.textContent = "载入预览…";
    el.appendChild(loading);
    el.classList.remove("hidden");
    return;
  }
  if (!found) {
    selPeekFullWord = view.lookup || view.word;
    const miss = document.createElement("div");
    miss.className = "sel-peek-text";
    miss.textContent = `未在已启用词典中找到「${view.word}」。`;
    el.appendChild(miss);
  } else {
    selPeekFullWord = (selected && selected.key) || view.word;
    const text = document.createElement("div");
    text.className = "sel-peek-text";
    text.textContent = (selected && selected.snippet)
      || (data && data.snippet) || "（无预览文本）";
    el.appendChild(text);
    const meta = document.createElement("div");
    meta.className = "sel-peek-meta";
    if (results.length > 1) {
      const pick = document.createElement("select");
      pick.className = "sel-peek-dict";
      pick.setAttribute("aria-label", "选择预览词典");
      results.forEach((r) => {
        pick.appendChild(new Option((r.dict_name || "").trim(), r.dict_id));
      });
      if (selected) pick.value = selected.dict_id;
      pick.onchange = () => {
        const chosen = results.find((r) => r.dict_id === pick.value);
        if (!chosen) return;
        view.selectedId = chosen.dict_id;
        selPeekFullWord = chosen.key || view.word;
        const wordEl = el.querySelector(".sel-peek-word");
        if (wordEl) wordEl.textContent = chosen.key || view.word;
        const textEl = el.querySelector(".sel-peek-text");
        if (textEl) textEl.textContent = chosen.snippet || "（无预览文本）";
        positionSelPop();
      };
      meta.appendChild(pick);
    } else if (selected) {
      meta.textContent = (selected.dict_name || "").trim();
    } else if (data) {
      meta.textContent = (data.dict_name || "").trim();
    }
    el.appendChild(meta);
  }
  const actions = document.createElement("div");
  actions.className = "sel-peek-actions";
  const open = document.createElement("button");
  open.type = "button";
  open.className = "primary-btn";
  open.textContent = found ? "打开完整词条" : "直接查询";
  open.onclick = (e) => { e.stopPropagation(); openSelPeekFull(); };
  actions.appendChild(open);
  if (view.reading) {
    const copy = document.createElement("button");
    copy.type = "button";
    copy.className = "link-btn";
    copy.textContent = "复制读音";
    copy.onclick = (e) => {
      e.stopPropagation();
      writeClipboard(view.reading +
        (view.accent != null ? "[" + view.accent + "]" : ""), "已复制读音");
    };
    actions.appendChild(copy);
  }
  el.appendChild(actions);
  el.classList.remove("hidden");
}

async function openSelPeek(seg, chip) {
  const el = selPeekEl();
  if (!el || !seg || !seg.word) return;
  const back = chip || null;
  clearSelPeek(); // also bumps selPeekSeq
  const seq = selPeekSeq;
  selPeekWord = seg.word;
  selPeekFullWord = seg.lookup || seg.word;
  selPeekReading = seg.reading;
  selPeekAccent = seg.accent;
  selPeekReturn = back;
  renderSelPeek({
    loading: true, word: seg.word, lookup: seg.lookup,
    reading: seg.reading, accent: seg.accent,
    data: null, results: [], selectedId: null,
  });
  positionSelPop();
  el.focus({ preventScroll: true });
  const queries = typeof TouitsuPitch !== "undefined" &&
      typeof TouitsuPitch.peekQueries === "function"
    ? TouitsuPitch.peekQueries(seg)
    : [seg.lookup || seg.word, seg.word].filter((v, i, a) => v && a.indexOf(v) === i);
  let data = null;
  for (const q of queries) {
    const params = new URLSearchParams({ q });
    if (state.ui.selectedTags.length) {
      params.set("tags", state.ui.selectedTags.join(","));
      params.set("tag_mode", "any");
    }
    applyScopeQuery(params);
    const ac = new AbortController();
    selPeekAbort = ac;
    try {
      const r = await fetch("/api/peek?" + params, { signal: ac.signal });
      if (r.ok) data = await r.json();
    } catch {
      data = null;
    }
    if (seq !== selPeekSeq) return;
    selPeekAbort = null;
    // Only a successful miss falls back; transport failure shows the error.
    if (!data || data.found) break;
  }
  if (seq !== selPeekSeq) return;
  const results = data && data.found
    ? (Array.isArray(data.results) && data.results.length ? data.results : [data])
    : [];
  const selectedId = (data && data.default_dict_id)
    || (results[0] && results[0].dict_id) || null;
  renderSelPeek({
    loading: false, word: seg.word, lookup: seg.lookup,
    reading: seg.reading, accent: seg.accent,
    data, results, selectedId,
  });
  positionSelPop();
}

function openSelPeekFull() {
  const w = selPeekFullWord || selPeekWord;
  if (!w) return;
  hideSelBubble();
  $("#query").value = w;
  switchTab("search");
  doSearch(w, { record: true, keepScroll: true, trailSource: "预览" });
}

async function loadSelReading(text) {
  if (!selReadingEl()) return; // older HTML: keep select-to-lookup working
  if (typeof TouitsuPitch === "undefined" || typeof TouitsuPitch.lemmaLabel !== "function") {
    return; // stale lib/pitch.js: leave the lookup bubble alone
  }
  const seq = selReadSeq;
  const ac = new AbortController();
  selReadAbort = ac;
  let data;
  try {
    const r = await fetch("/api/pitch?q=" + encodeURIComponent(text), { signal: ac.signal });
    if (!r.ok) return;
    data = await r.json();
  } catch {
    return;
  } finally {
    if (selReadAbort === ac) selReadAbort = null;
  }
  if (seq !== selReadSeq) return;
  const pop = selPopRoot(), el = selReadingEl();
  if (!pop || !el || pop.classList.contains("hidden")) return;
  if (!buildSelReading(data && data.morphemes)) return;
  positionSelPop();
}

function dropSelReading() {
  clearSelReading();
  positionSelPop();
}

function showSelBubble(text, rect) {
  selRect = rect || selectionRect();
  const b = $("#sel-bubble");
  b.textContent = "查 「" + text.slice(0, 12) + "」";
  b.dataset.word = text;
  clearSelReading();
  b.classList.remove("hidden");
  const pop = $("#sel-pop");
  if (pop) pop.classList.remove("hidden");
  positionSelPop();
  if (state.ui.selectionReading) loadSelReading(text);
}
function selectionRect() {
  const sel = window.getSelection ? window.getSelection() : null;
  if (sel && sel.rangeCount) {
    const r = sel.getRangeAt(0).getBoundingClientRect();
    if (r && (r.width || r.height)) return r;
  }
  return { left: lastMouse.x, top: lastMouse.y, right: lastMouse.x, bottom: lastMouse.y, width: 0, height: 0 };
}
function hideSelBubble() {
  const pop = selPopRoot();
  if (!pop || pop.classList.contains("hidden")) return;
  pop.classList.add("hidden");
  const b = $("#sel-bubble");
  if (b) b.classList.add("hidden");
  selRect = null;
  clearSelReading();
}
$("#sel-bubble").onclick = () => {
  const w = $("#sel-bubble").dataset.word;
  hideSelBubble();
  $("#query").value = w;
  switchTab("search");
  doSearch(w, {
    record: true, fromSelection: true, trim: true, keepScroll: true,
  });
};
if (selReadingEl()) {
  selReadingEl().addEventListener("mousedown", (e) => e.preventDefault());
  // The label button handles itself; this covers the pill's padding so an
  // edge click still expands instead of silently doing nothing.
  selReadingEl().addEventListener("click", (e) => {
    if (e.target.closest && e.target.closest(
      ".sel-reading-label, .sel-ribbon, .sel-token, .sel-connector"
    )) return;
    toggleSelRibbon();
  });
}
  // Escape layering is handled by the unified global keydown dispatcher below.
document.addEventListener("mouseup", (e) => {
  if (e.target.closest && e.target.closest("#sel-pop, #sel-bubble")) return;
  setTimeout(() => {
    const sel = window.getSelection ? String(window.getSelection()) : "";
    const t = TouitsuState.cleanSelection(sel);
    if (t && !/INPUT|TEXTAREA/.test(document.activeElement.tagName)) showSelBubble(t, selectionRect());
    else hideSelBubble();
  }, 0);
});
document.addEventListener("scroll", (e) => {
  // Scrolling inside the Peek card must not dismiss the whole selection
  // stack; only page/iframe scrolling does.
  const t = e.target;
  if (t && t.closest && t.closest("#sel-pop")) return;
  hideSelBubble();
}, true);
async function clipboardLookup() {
  if (!window.isSecureContext) {
    toast("剪贴板读取需要 localhost 或 HTTPS；局域网 HTTP 下不可用");
    return;
  }
  try {
    const t = TouitsuState.cleanSelection(await navigator.clipboard.readText());
    if (!t) { toast("剪贴板无可查词文本"); return; }
    $("#query").value = t;
    switchTab("search");
    doSearch(t, { record: true, keepScroll: true });
  } catch {
    toast("无法读取剪贴板（需授权）");
  }
}
$("#btn-recommend").onclick = () => toggleRecommendShelf();

window.addEventListener("message", (e) => {
  const frames = [...document.querySelectorAll("#results iframe, #entry-panel-frame")];
  const frame = frames.find((f) => f.contentWindow === e.source);
  if (!frame) return;
  const m = e.data || {};
  if (m.type === "entry") {
    const word = String(m.word || "").trim();
    if (!word) return;
    $("#query").value = word;
    doSearch(word);
  } else if (m.type === "audio") {
    if (typeof m.url === "string" && m.url.startsWith("/api/resource/") &&
        /\.(mp3|wav|ogg|m4a|spx|aac|opus|flac)(\?|$)/i.test(m.url)) {
      playAudio(m.url);
    }
  } else if (m.type === "selection") {
    const t = TouitsuState.cleanSelection(m.text);
    if (t) {
      let rect = m.rect;
      if (rect) {
        const fr = frame.getBoundingClientRect();
        rect = { left: rect.left + fr.left, top: rect.top + fr.top, right: rect.right + fr.left, bottom: rect.bottom + fr.top, width: rect.width, height: rect.height };
      }
      showSelBubble(t, rect || selectionRect());
    }
  } else if (m.type === "measure") {
    const section = frame.closest(".dict-section");
    if (section && (section.classList.contains("collapsed") || section.offsetParent === null)) return;
    const cur = parseInt(frame.style.height || "0", 10) || 0;
    const r = TouitsuMeasure.nextFrameHeight(m.height, { current: cur, max: 1200, padding: 2, epsilon: 2 });
    if (r.changed) frame.style.height = r.height + "px";
    frame.style.overflow = r.scroll ? "auto" : "hidden";
    scheduleMasonry(frame.closest(".cluster"));
  } else if (m.type === "visible-entry") {
    const key = String(m.key || "").trim();
    const fr = frame.getBoundingClientRect();
    if (key && fr.bottom > 0 && fr.top < window.innerHeight) {
      if ((state.sideIndexJumpUntil || 0) > performance.now()) return;
      const sec = frame.closest(".dict-section");
      if (state.ui.resultView === "list" && sec && sec !== activeListSection()) {
        // Other cards can be visible below the current section; only the
        // section under the reading line owns the word-index highlight.
        return;
      }
      if (sec) sec._visibleKey = key;
      updateSideIndexActive(key);
    }
  } else if (m.type === "copy-result") {
    const target = state.pendingCopies.get(m.id);
    if (target && target === frame) {
      state.pendingCopies.delete(m.id);
      writeClipboard(String(m.text || ""));
    }
  }
});

function scopeValue() {
  if (state.ui.dictFilter) return "dict:" + state.ui.dictFilter;
  if (state.ui.group) return "group:" + state.ui.group;
  return "";
}
function applyScopeQuery(params) {
  if (state.ui.dictFilter) params.set("dicts", state.ui.dictFilter);
  else if (state.ui.group) params.set("groups", state.ui.group);
}
function setScopeFromSelect(value) {
  if (value.startsWith("dict:")) {
    state.ui.dictFilter = value.slice(5);
    state.ui.group = "";
  } else if (value.startsWith("group:")) {
    state.ui.group = value.slice(6);
    state.ui.dictFilter = "";
  } else {
    state.ui.group = "";
    state.ui.dictFilter = "";
  }
}
async function loadDicts() {
  state.dicts = await (await fetch("/api/dictionaries")).json();
  state.tagRegistry = await (await fetch("/api/tags")).json();
  const groupCounts = new Map();
  state.dicts.forEach((d) => {
    [...new Set(d.groups || [])].forEach((g) => {
      groupCounts.set(g, (groupCounts.get(g) || 0) + 1);
    });
  });
  const multiGroups = [...groupCounts.entries()]
    .filter(([, count]) => count >= 2)
    .map(([g]) => g);
  const sel = $("#group-select");
  sel.innerHTML = "";
  const all = document.createElement("option");
  all.value = "";
  all.textContent = "全部（不限分组/单词典）";
  sel.appendChild(all);
  if (multiGroups.length) {
    const og = document.createElement("optgroup");
    og.label = "分组（多部词典）";
    multiGroups.forEach((g) => {
      const o = document.createElement("option");
      o.value = "group:" + g;
      o.textContent = `分组：${g}（${groupCounts.get(g)} 部）`;
      og.appendChild(o);
    });
    sel.appendChild(og);
  }
  const searchable = state.dicts.filter((d) => d.enabled);
  if (searchable.length) {
    const od = document.createElement("optgroup");
    od.label = "单词典";
    searchable.forEach((d) => {
      const o = document.createElement("option");
      o.value = "dict:" + d.id;
      o.textContent = "词典：" + d.name;
      od.appendChild(o);
    });
    sel.appendChild(od);
  }
  // Drop a stale group/dictionary selection instead of silently querying an
  // empty scope. A group used by only one dictionary stays a dictionary-scope
  // choice, not a fake "multi-dictionary group".
  if (state.ui.group && !multiGroups.includes(state.ui.group)) state.ui.group = "";
  if (state.ui.dictFilter && !searchable.some((d) => d.id === state.ui.dictFilter)) {
    state.ui.dictFilter = "";
  }
  sel.value = scopeValue();
  renderChips();
  renderSelectedBar();
  renderRecents();
  renderTagSelectMode();
  renderMatchMode();
  renderEmptyState();
}

/* ---- tag panel + selected bar ---- */
function renderChips() {
  const box = $("#tag-chips");
  box.innerHTML = "";
  const all = allTagIds();
  all.forEach((tag) => {
    const c = document.createElement("button");
    c.className = "chip" + (state.ui.selectedTags.includes(tag) ? " on" : "");
    c.setAttribute("aria-pressed", state.ui.selectedTags.includes(tag) ? "true" : "false");
    const d = applyChipColor(c, tag);
    c.textContent = d.label;
    c.onclick = (e) => {
      const r = TouitsuTags.applyClickMode(
        all, state.ui.selectedTags, tag, state.ui.tagSelectMode,
        { ctrl: e.ctrlKey || e.metaKey, shift: e.shiftKey }, state.anchor
      );
      state.ui.selectedTags = r.selected;
      state.anchor = r.anchor;
      saveUI();
      renderChips();
      renderSelectedBar();
      rerunIfQuery();
    };
    box.appendChild(c);
  });
}

function renderSelectedBar() {
  updateFilterToggleBadge();
  const bar = $("#selected-bar");
  bar.innerHTML = "";
  if (!state.ui.selectedTags.length) {
    bar.classList.add("hidden");
    return;
  }
  bar.classList.remove("hidden");
  const label = document.createElement("span");
  label.className = "sel-label";
  label.textContent = "已选标签";
  bar.appendChild(label);
  state.ui.selectedTags.forEach((tag) => {
    const c = document.createElement("button");
    c.className = "chip on";
    const d = applyChipColor(c, tag);
    c.textContent = d.label + " ";
    const x = document.createElement("span");
    x.className = "x";
    x.textContent = "×";
    c.appendChild(x);
    c.title = "点击移除";
    c.onclick = () => {
      state.ui.selectedTags = TouitsuTags.toggleTag(state.ui.selectedTags, tag);
      saveUI();
      renderChips();
      renderSelectedBar();
      rerunIfQuery();
    };
    bar.appendChild(c);
  });
  const clear = document.createElement("button");
  clear.className = "link-btn";
  clear.textContent = "清空";
  clear.onclick = () => {
    state.ui.selectedTags = TouitsuTags.clearSelection();
    saveUI();
    renderChips();
    renderSelectedBar();
    rerunIfQuery();
  };
  bar.appendChild(clear);
}

function renderMatchMode() {
  document.querySelectorAll("#match-mode button").forEach((b) => {
    b.classList.toggle("on", b.dataset.mode === state.ui.matchMode);
  });
  updateFilterToggleBadge();
}

/* ---- persistent recents (always visible) ---- */
function renderRecents() {
  const bar = $("#recents-bar");
  bar.innerHTML = "";
  if (!state.ui.recents.length) {
    bar.classList.add("hidden");
    return;
  }
  bar.classList.remove("hidden");
  const label = document.createElement("span");
  label.className = "sel-label";
  label.textContent = "最近查询";
  bar.appendChild(label);
  state.ui.recents.forEach((w) => {
    const b = document.createElement("button");
    b.className = "chip";
    b.lang = "ja";
    b.textContent = w;
    b.title = "点击回跳";
    b.onclick = () => {
      $("#query").value = w;
      switchTab("search");
      doSearch(w, { record: true, keepScroll: true });
    };
    bar.appendChild(b);
  });
}

/* ---- daily recommendation shelf (local dictionaries only) ---- */
function localDay() {
  const d = new Date();
  return `${d.getFullYear()}-${String(d.getMonth() + 1).padStart(2, "0")}-`
    + String(d.getDate()).padStart(2, "0");
}

function syncRecommendDay() {
  const day = localDay();
  if (state.ui.recommendDay !== day) {
    state.ui.recommendDay = day;
    state.ui.recommendRotation = 0;
    state.ui.recommendFamiliar = state.ui.recents.slice(0, 12).join(",");
    saveUI();
  } else if (!state.ui.recommendFamiliar && state.ui.recents.length) {
    // Upgrade path for states written before recommendFamiliar existed.
    state.ui.recommendFamiliar = state.ui.recents.slice(0, 12).join(",");
    saveUI();
  }
  return day;
}

function recommendClusters() {
  return (state.recommend.data && state.recommend.data.clusters) || [];
}

function recommendCards() {
  return recommendClusters().flatMap((c) => c.words || []);
}

function recommendWritingParts(card) {
  return typeof TouitsuPitch.writingParts === "function"
    ? TouitsuPitch.writingParts(card && card.morphemes) : [];
}

function recommendReadingPlain(card) {
  const parts = recommendWritingParts(card);
  if (!parts.length) return "";
  return parts.map((p) => p.content && p.accent != null
    ? p.text + "[" + p.accent + "]" : p.text).join("");
}

function fillRecommendReading(el, card) {
  const parts = recommendWritingParts(card);
  if (!parts.length) return false;
  parts.forEach((part) => {
    if (part.content && part.accent != null) {
      const segs = TouitsuPitch.accentSegments(part.text, part.accent);
      segs.forEach((seg) => {
        if (!seg.hit) {
          el.appendChild(document.createTextNode(seg.text));
          return;
        }
        const mark = document.createElement("span");
        mark.className = "pitch-hit";
        mark.textContent = seg.text;
        el.appendChild(mark);
      });
      el.appendChild(document.createTextNode("[" + part.accent + "]"));
      return;
    }
    el.appendChild(document.createTextNode(part.text));
  });
  return true;
}

function recommendPeekEl() {
  return $("#recommend-peek");
}

function hideRecommendPeek() {
  const p = state.recommendPeek;
  clearTimeout(p.showTimer);
  clearTimeout(p.hideTimer);
  clearTimeout(p.timeoutTimer);
  p.showTimer = null;
  p.hideTimer = null;
  p.timeoutTimer = null;
  p.seq += 1;
  if (p.abort) { p.abort.abort(); p.abort = null; }
  const el = recommendPeekEl();
  if (el) {
    el.classList.add("hidden");
    el.textContent = "";
  }
  p.word = "";
  p.fullWord = "";
  p.data = null;
  p.results = [];
  p.selectedId = null;
  p.anchor = null;
  p.error = "";
}

const RECOMMEND_PEEK_HOVER_DELAY = 420;
const RECOMMEND_PEEK_TIMEOUT = 12000;

function recommendPeekHoverEnabled() {
  return !window.matchMedia
    || window.matchMedia("(hover: hover) and (pointer: fine)").matches;
}

function scheduleRecommendPeek(card, delay = RECOMMEND_PEEK_HOVER_DELAY) {
  const p = state.recommendPeek;
  clearTimeout(p.showTimer);
  clearTimeout(p.hideTimer);
  p.showTimer = setTimeout(() => {
    p.showTimer = null;
    showRecommendPeek(card);
  }, delay);
}

function scheduleHideRecommendPeek(delay = 220) {
  const p = state.recommendPeek;
  clearTimeout(p.hideTimer);
  clearTimeout(p.showTimer);
  p.showTimer = null;
  p.hideTimer = setTimeout(() => {
    p.hideTimer = null;
    hideRecommendPeek();
  }, delay);
}

function positionRecommendPeek(anchor) {
  const el = recommendPeekEl();
  if (!el || !anchor || el.classList.contains("hidden")) return;
  // Reset any previous dynamic height cap before measuring natural dimensions.
  el.style.maxHeight = "";
  const rect = anchor.getBoundingClientRect();
  const w = el.offsetWidth;
  const h = el.offsetHeight;
  if (window.TouitsuPeekPos && typeof TouitsuPeekPos.placeAroundAnchor === "function") {
    const pos = TouitsuPeekPos.placeAroundAnchor(
      rect,
      { width: w, height: h },
      { width: window.innerWidth, height: window.innerHeight },
      { margin: 8, minHeight: 108, pointer: lastMouse }
    );
    if (pos.maxHeight != null) {
      el.style.maxHeight = pos.maxHeight + "px";
      if (pos.placement === "top") {
        // Re-align above anchor after applying the tighter maxHeight cap.
        const cappedH = el.offsetHeight;
        el.style.left = pos.left + "px";
        el.style.top = Math.max(8, Math.round(rect.top - cappedH - 8)) + "px";
        return;
      }
    }
    el.style.left = pos.left + "px";
    el.style.top = pos.top + "px";
    return;
  }
  const margin = 8;
  let left = rect.right + margin;
  if (left + w > window.innerWidth - margin) left = rect.left - w - margin;
  if (left < margin) left = Math.max(margin,
    Math.min(rect.left + rect.width / 2 - w / 2, window.innerWidth - w - margin));
  let top = Math.max(margin, Math.min(rect.top, window.innerHeight - h - margin));
  el.style.left = left + "px";
  el.style.top = top + "px";
}

async function showRecommendPeek(card) {
  const p = state.recommendPeek;
  const el = recommendPeekEl();
  if (!el || !card) return;
  const exploreOpen = !!(state.explore && state.explore.open);
  if (!exploreOpen) {
    if (!state.recommendOpen) return;
    const shelf = $("#recommend-shelf");
    if (shelf && shelf.classList.contains("hidden")) return;
  }
  const word = card.dataset.word || "";
  if (!word) return;
  p.anchor = card;
  if (p.word === word && p.data && !el.classList.contains("hidden")) {
    positionRecommendPeek(card);
    return;
  }
  p.word = word;
  p.fullWord = word;
  p.data = null;
  p.results = [];
  p.selectedId = null;
  p.error = "";
  const seq = ++p.seq;
  if (p.timeoutTimer) { clearTimeout(p.timeoutTimer); p.timeoutTimer = null; }
  if (p.abort) p.abort.abort();
  const ac = new AbortController();
  p.abort = ac;
  renderRecommendPeek({ loading: true, word: word });
  positionRecommendPeek(card);
  let data = null;
  let error = "";
  let timedOut = false;
  const timer = setTimeout(() => { timedOut = true; ac.abort(); }, RECOMMEND_PEEK_TIMEOUT);
  p.timeoutTimer = timer;
  try {
    const r = await fetch("/api/peek?q=" + encodeURIComponent(word), { signal: ac.signal });
    if (r.ok) data = await r.json();
    else error = `预览加载失败（HTTP ${r.status}）`;
  } catch {
    if (seq !== p.seq || p.word !== word) return;
    error = timedOut
      ? "预览加载超时：本地词典可能仍在建立索引或刚载入，请稍后重试。"
      : "预览加载失败：无法连接本地服务。";
  }
  clearTimeout(timer);
  if (p.timeoutTimer === timer) p.timeoutTimer = null;
  if (seq !== p.seq || p.word !== word) return;
  if (p.abort === ac) p.abort = null;
  if (!data) {
    p.error = error || "预览加载失败，请重试。";
    renderRecommendPeek({
      loading: false, error: p.error, word: word,
      data: null, results: [], selectedId: null,
    });
    positionRecommendPeek(card);
    return;
  }
  const results = data && data.found
    ? (Array.isArray(data.results) && data.results.length ? data.results : [data])
    : [];
  p.data = data;
  p.results = results;
  p.selectedId = (data && data.default_dict_id) || (results[0] && results[0].dict_id) || null;
  renderRecommendPeek({
    loading: false, word: word, data: data, results: results,
    selectedId: p.selectedId,
  });
  positionRecommendPeek(card);
}

function renderRecommendPeek(view) {
  const el = recommendPeekEl();
  if (!el) return;
  el.textContent = "";
  const p = state.recommendPeek;
  const results = view.results || [];
  const selected = results.find((r) => r.dict_id === view.selectedId)
    || results[0] || null;
  const data = view.data;
  const found = !!(selected || (data && data.found));
  const wordText = (selected && selected.key) || (data && data.key) || view.word;
  p.fullWord = wordText;
  const head = document.createElement("div");
  head.className = "rp-head";
  const word = document.createElement("span");
  word.className = "rp-word";
  word.lang = "ja";
  word.textContent = wordText;
  const close = document.createElement("button");
  close.type = "button";
  close.className = "link-btn rp-close";
  close.textContent = "×";
  close.title = "关闭预览";
  close.setAttribute("aria-label", "关闭预览");
  close.onclick = (e) => { e.stopPropagation(); hideRecommendPeek(); };
  head.append(word, close);
  el.appendChild(head);
  if (view.loading) {
    const loading = document.createElement("div");
    loading.className = "rp-text";
    loading.textContent = "载入大意…";
    el.appendChild(loading);
    el.classList.remove("hidden");
    return;
  }
  if (view.error) {
    const errorText = document.createElement("div");
    errorText.className = "rp-text rp-error";
    errorText.textContent = view.error;
    el.appendChild(errorText);
    const errorActions = document.createElement("div");
    errorActions.className = "rp-actions";
    const retry = document.createElement("button");
    retry.type = "button";
    retry.className = "primary-btn";
    retry.textContent = "重试";
    retry.onclick = (e) => { e.stopPropagation(); showRecommendPeek(p.anchor); };
    const direct = document.createElement("button");
    direct.type = "button";
    direct.className = "link-btn";
    direct.textContent = "直接查询";
    direct.onclick = (e) => {
      e.stopPropagation();
      hideRecommendPeek();
      openRecommendWord(view.word);
    };
    errorActions.append(retry, direct);
    el.appendChild(errorActions);
    el.classList.remove("hidden");
    return;
  }
  const text = document.createElement("div");
  text.className = "rp-text";
  text.textContent = found
    ? ((selected && selected.snippet) || (data && data.snippet) || "（无预览文本）")
    : `未在已启用词典中找到「${view.word}」。`;
  el.appendChild(text);
  const meta = document.createElement("div");
  meta.className = "rp-meta";
  if (results.length > 1) {
    const pick = document.createElement("select");
    pick.className = "rp-dict";
    pick.setAttribute("aria-label", "选择预览词典");
    results.forEach((r) => {
      pick.appendChild(new Option((r.dict_name || "").trim(), r.dict_id));
    });
    if (selected) pick.value = selected.dict_id;
    pick.onchange = () => {
      const chosen = results.find((r) => r.dict_id === pick.value);
      if (!chosen) return;
      p.selectedId = chosen.dict_id;
      p.fullWord = chosen.key || view.word;
      word.textContent = chosen.key || view.word;
      text.textContent = chosen.snippet || "（无预览文本）";
      positionRecommendPeek(p.anchor);
    };
    meta.appendChild(pick);
  } else if (selected) {
    meta.textContent = (selected.dict_name || "").trim();
  } else if (data) {
    meta.textContent = (data.dict_name || "").trim();
  }
  if (meta.childNodes.length || meta.textContent) el.appendChild(meta);
  const actions = document.createElement("div");
  actions.className = "rp-actions";
  const open = document.createElement("button");
  open.type = "button";
  open.className = "primary-btn";
  open.textContent = found ? "详细查询" : "直接查询";
  open.onclick = (e) => {
    e.stopPropagation();
    const target = p.fullWord || view.word;
    hideRecommendPeek();
    openRecommendWord(target);
  };
  actions.appendChild(open);
  const hint = document.createElement("span");
  hint.className = "hint";
  hint.textContent = "悬停预览不写历史";
  actions.appendChild(hint);
  el.appendChild(actions);
  el.classList.remove("hidden");
}

function makeRecommendCard(w) {
  const card = document.createElement("button");
  card.type = "button";
  card.className = "recommend-card";
  card.lang = "ja";
  const word = document.createElement("span");
  word.className = "recommend-card-word";
  word.textContent = w.word;
  card.appendChild(word);
  const readingText = recommendReadingPlain(w);
  if (readingText) {
    const reading = document.createElement("span");
    reading.className = "recommend-card-reading";
    reading.title = "UniDic 读音与音调，供参考";
    fillRecommendReading(reading, w);
    card.appendChild(reading);
  }
  card.dataset.word = w.word;
  card.onclick = () => openRecommendWord(w.word);
  // Deliberate delay: a passing cursor should not pop a preview over the
  // cards. Hover stays off on touch/coarse pointers; clicking always works.
  card.addEventListener("mouseenter", () => {
    if (!recommendPeekHoverEnabled()) return;
    if (state.recommendPeek.word
        && state.recommendPeek.word !== card.dataset.word) {
      hideRecommendPeek();
    }
    scheduleRecommendPeek(card);
  });
  card.addEventListener("mouseleave", () => {
    if (!recommendPeekHoverEnabled()) return;
    scheduleHideRecommendPeek();
  });
  return card;
}

function renderRecommendRow(cluster, body) {
  const row = document.createElement("div");
  row.className = "recommend-row";
  const head = document.createElement("div");
  head.className = "recommend-row-head";
  const label = document.createElement("span");
  label.className = "recommend-row-title";
  label.textContent = (cluster.kind === "familiar" ? "熟悉词群" : "新词群")
    + (cluster.seed && cluster.seed.word ? " · " + cluster.seed.word : "");
  head.appendChild(label);
  row.appendChild(head);

  const grid = document.createElement("div");
  grid.className = "recommend-cards";
  (cluster.words || []).forEach((w) => grid.appendChild(makeRecommendCard(w)));
  row.appendChild(grid);
  body.appendChild(row);
}

function renderRecommendShelf() {
  const shelf = $("#recommend-shelf");
  if (!shelf) return;
  hideRecommendPeek();
  const rec = state.recommend;
  const show = state.recommendOpen &&
    (rec.ready || rec.loading || rec.building || !!rec.error);
  shelf.classList.toggle("hidden", !show);
  const toggle = $("#btn-recommend");
  if (toggle) {
    toggle.classList.toggle("on", state.recommendOpen);
    toggle.setAttribute("aria-pressed", state.recommendOpen ? "true" : "false");
  }
  if (!show) return;

  const refresh = $("#recommend-refresh");
  const anki = $("#recommend-anki");
  const rebuild = $("#recommend-rebuild");
  const explore = $("#recommend-explore");
  const ready = !!rec.ready && !!rec.data;
  if (refresh) refresh.disabled = !ready || rec.loading || rec.building;
  if (anki) anki.disabled = !ready || rec.loading || !recommendCards().length;
  if (explore) explore.disabled = !ready || rec.loading || rec.building;
  if (rebuild) {
    // Keep the rebuild control available after a failed attempt so the user
    // can retry instead of watching it disappear.
    rebuild.classList.toggle(
      "hidden", !(ready && (rec.stale || rec.error)) || rec.building
    );
    rebuild.disabled = rec.building;
  }

  const body = $("#recommend-body");
  if (!body) return;
  body.textContent = "";
  if (rec.building && !ready) {
    const note = document.createElement("div");
    note.className = "recommend-note";
    note.textContent = "正在准备今日词单…";
    body.appendChild(note);
    const progress = document.createElement("div");
    progress.className = "recommend-progress";
    const bar = document.createElement("span");
    const pct = rec.job && Number.isFinite(rec.job.percent) ? rec.job.percent : 0;
    bar.style.width = Math.max(2, Math.min(100, pct)) + "%";
    progress.appendChild(bar);
    body.appendChild(progress);
    return;
  }
  if (rec.error && !ready) {
    const note = document.createElement("div");
    note.className = "recommend-note";
    note.textContent = rec.error;
    if (hasThesaurusSources()) {
      const retry = document.createElement("button");
      retry.className = "link-btn";
      retry.textContent = rec.stale ? "重建词单" : "准备今日词单";
      retry.onclick = () => {
        state.recommend.autoTried = true;
        startRecommendJob();
      };
      note.appendChild(document.createTextNode(" "));
      note.appendChild(retry);
    }
    body.appendChild(note);
    return;
  }
  if (!ready) {
    const note = document.createElement("div");
    note.className = "recommend-note";
    note.textContent = rec.loading ? "载入今日词单…" : "今日词单尚未准备。";
    body.appendChild(note);
    return;
  }
  const clusters = recommendClusters();
  clusters.forEach((c) => renderRecommendRow(c, body));
  if (!clusters.length) {
    const note = document.createElement("div");
    note.className = "recommend-note";
    note.textContent = "本机词典还没有足够的词群关系。";
    body.appendChild(note);
  }
  // A failed rebuild used to disappear because the error was only rendered
  // when there was no previous shelf. Keep it visible next to the old cards.
  if (rec.error) {
    const note = document.createElement("div");
    note.className = "recommend-note danger-link";
    note.textContent = rec.error;
    const retry = document.createElement("button");
    retry.className = "link-btn";
    retry.textContent = "重试重建";
    retry.onclick = () => {
      state.recommend.autoTried = true;
      startRecommendJob();
    };
    note.appendChild(document.createTextNode(" "));
    note.appendChild(retry);
    body.appendChild(note);
  }
}

function toggleRecommendShelf(force) {
  const next = typeof force === "boolean" ? force : !state.recommendOpen;
  if (next && !state.dicts.some((d) => d.enabled)) {
    toast("请先导入并启用词典");
    state.recommendOpen = false;
    renderRecommendShelf();
    return;
  }
  state.recommendOpen = next;
  if (state.recommendOpen && !state.recommend.ready &&
      !state.recommend.loading && !state.recommend.building) {
    loadRecommendations();
  }
  renderRecommendShelf();
  if (state.recommendOpen) {
    const shelf = $("#recommend-shelf");
    if (shelf && !shelf.classList.contains("hidden")) {
      shelf.scrollIntoView({ behavior: "smooth", block: "nearest" });
    }
  }
}

function closeRecommendShelf() {
  state.recommendOpen = false;
  renderRecommendShelf();
}

function hasThesaurusSources() {
  return state.dicts.some(
    (d) => d.enabled && (d.tags || []).includes("thesaurus")
  );
}

async function loadRecommendations() {
  if (state.recommend.loading) return;
  const day = syncRecommendDay();
  const seq = ++state.recommend.seq;
  state.recommend.loading = true;
  state.recommend.error = "";
  renderRecommendShelf();
  const params = new URLSearchParams({
    day: day,
    rotation: String(state.ui.recommendRotation || 0),
  });
  if (state.ui.recommendFamiliar) {
    params.set("familiar", state.ui.recommendFamiliar);
  }
  let data = null;
  let ok = false;
  try {
    const r = await fetch("/api/recommend/today?" + params);
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    data = await r.json();
    ok = true;
  } catch {}
  if (seq !== state.recommend.seq) return;
  state.recommend.loading = false;
  if (!ok || !data) {
    state.recommend.error = "今日词单加载失败";
    renderRecommendShelf();
    return;
  }
  state.recommend.stale = !!data.stale;
  state.recommend.building = !!data.building;
  state.recommend.job = data.job || null;
  if (data.ready) {
    state.recommend.ready = true;
    state.recommend.data = data;
    state.recommend.error = "";
    renderRecommendShelf();
    return;
  }
  state.recommend.ready = false;
  state.recommend.data = null;
  if (data.building || data.job) {
    state.recommend.building = true;
    renderRecommendShelf();
    pollRecommendJob(data.job && data.job.id);
    return;
  }
  if (!hasThesaurusSources()) {
    state.recommend.error = "今日词单需要至少一部带「类语」标签的词典；请先导入并启用类语词典。";
    renderRecommendShelf();
    return;
  }
  if (!state.recommend.autoTried) {
    state.recommend.autoTried = true;
    startRecommendJob();
    return;
  }
  state.recommend.error = data.stale
    ? "词典已变化，请重建今日词单" : "今日词单尚未准备";
  renderRecommendShelf();
}

async function startRecommendJob() {
  if (state.recommend.building) return;
  state.recommend.building = true;
  state.recommend.error = "";
  renderRecommendShelf();
  try {
    const r = await fetch("/api/jobs/recommend", { method: "POST" });
    if (r.status === 409) {
      state.recommend.building = false;
      const err = await r.json().catch(() => ({}));
      state.recommend.error = err.detail || "后台任务队列已满，稍后再试";
      renderRecommendShelf();
      return;
    }
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    const data = await r.json();
    state.recommend.job = {
      id: data.job_id,
      state: data.queued ? "queued" : "running",
      phase: data.queued ? "排队中" : "准备中",
      percent: 0,
    };
    renderRecommendShelf();
    pollRecommendJob(data.job_id);
  } catch {
    state.recommend.building = false;
    state.recommend.error = "无法启动今日词单准备";
    renderRecommendShelf();
  }
}

async function pollRecommendJob(jobId) {
  const token = ++state.recommend.pollSeq;
  for (let i = 0; i < 300; i++) {
    await new Promise((r) => setTimeout(r, 900));
    if (token !== state.recommend.pollSeq) return;
    if (jobId) {
      let job = null;
      try {
        const r = await fetch("/api/jobs/" + encodeURIComponent(jobId));
        if (r.ok) job = await r.json();
      } catch {}
      if (token !== state.recommend.pollSeq) return;
      if (job) {
        state.recommend.job = job;
        state.recommend.building = ["running", "queued", "cancelling"].includes(job.state);
        if (job.state === "done") {
          state.recommend.building = false;
          loadRecommendations();
          return;
        }
        if (job.state === "error") {
          state.recommend.building = false;
          state.recommend.error = "准备失败：" + (job.error || "未知错误");
          toast(state.recommend.error);
          renderRecommendShelf();
          return;
        }
        if (job.state === "cancelled") {
          state.recommend.building = false;
          state.recommend.error = "今日词单准备已取消";
          toast(state.recommend.error);
          renderRecommendShelf();
          return;
        }
        renderRecommendShelf();
        continue;
      }
    }
    // Fallback to the status endpoint when the job id is unavailable or has
    // expired; it tells us whether another recommendation build is running.
    try {
      const r = await fetch("/api/recommend/status");
      if (r.ok) {
        const st = await r.json();
        if (token !== state.recommend.pollSeq) return;
        state.recommend.job = st.job || null;
        state.recommend.building = !!st.building;
        if (!st.building) {
          loadRecommendations();
          return;
        }
        renderRecommendShelf();
      }
    } catch {}
  }
}

function openRecommendWord(word) {
  if (!word) return;
  hideRecommendPeek();
  if (state.explore.open) closeExplore({ restoreFocus: false, keepHistory: true });
  state.recommendOpen = false;
  renderRecommendShelf();
  switchTab("search");
  $("#query").value = word;
  doSearch(word, { record: true, keepScroll: true });
}

function exportRecommendAnki() {
  const items = recommendCards()
    .filter((w) => w && w.dict_id && (w.key || w.word))
    .map((w) => ({ dict_id: w.dict_id, key: w.key || w.word }));
  if (!items.length) {
    toast("今日词单没有可导出的词条");
    return;
  }
  exportAnki(items, null);
}

/* ---- 类语探索 / thesaurus explorer ------------------------------------ */
const EXPLORE_TYPE_ORDER = ["dual", "ja_zh", "ja_ja", "thesaurus", "etymology"];
const EXPLORE_LABEL = "类语探索";

function exploreTypeLabel(tag) {
  return TouitsuTags.displayTag(tag, state.tagRegistry).label;
}

function openExplore(opts = {}) {
  if (!state.dicts.some((d) => d.enabled)) {
    toast("请先导入并启用词典");
    return;
  }
  const fromHistory = !!opts.fromHistory;
  hideRecommendPeek();
  if (!fromHistory) {
    state.explore.returnFocus = document.activeElement;
    state.history = TouitsuHistory.push(state.history, EXPLORE_LABEL);
    state.trail = TouitsuTrail.push(state.trail, {
      word: EXPLORE_LABEL, kind: "explore",
    });
    renderBreadcrumb();
    state.explore.rows = [];
    state.explore.total = 0;
    state.explore.types = {};
    state.explore.offset = 0;
    state.explore.page = 0;
    state.explore.scrollTop = 0;
    state.explore.error = "";
    state.explore.live = false;
  } else if (!state.explore.returnFocus) {
    state.explore.returnFocus = document.activeElement;
  }
  state.explore.open = true;
  state.explore.loading = false;
  document.body.classList.add("explore-open");
  const view = $("#explore-view");
  if (view) view.classList.remove("hidden");
  const q = $("#explore-query");
  if (q) q.value = state.explore.q;
  renderExplore();
  if (fromHistory && state.explore.rows.length) {
    const body = $("#explore-body");
    if (body) body.scrollTop = state.explore.scrollTop || 0;
    return;
  }
  loadExplorePage(!fromHistory).then(() => {
    if (state.explore.open) {
      const input = $("#explore-query");
      if (input) input.focus();
    }
  });
}

function showExploreFromHistory() {
  openExplore({ fromHistory: true });
}

function closeExplore(opts = {}) {
  if (!state.explore.open) return;
  const body = $("#explore-body");
  if (body) state.explore.scrollTop = body.scrollTop;
  state.explore.open = false;
  state.explore.seq += 1;
  if (state.explore.abort) {
    state.explore.abort.abort();
    state.explore.abort = null;
  }
  clearTimeout(state.explore.searchTimer);
  state.explore.searchTimer = null;
  state.explore.loading = false;
  document.body.classList.remove("explore-open");
  const view = $("#explore-view");
  if (view) view.classList.add("hidden");
  hideRecommendPeek();
  const back = state.explore.returnFocus;
  state.explore.returnFocus = null;
  if (opts.restoreFocus !== false && back && document.contains(back)) {
    try { back.focus({ preventScroll: true }); } catch {}
  }
}

async function loadExplorePage(reset) {
  if (!state.explore.open) return;
  const seq = ++state.explore.seq;
  if (state.explore.abort) state.explore.abort.abort();
  const ac = new AbortController();
  state.explore.abort = ac;
  state.explore.loading = true;
  if (reset) {
    state.explore.page = 0;
    state.explore.rows = [];
    state.explore.total = 0;
    state.explore.offset = 0;
    state.explore.scrollTop = 0;
    state.explore.error = "";
    state.explore.live = false;
  }
  renderExplore();
  const offset = state.explore.page * state.explore.limit;
  const params = new URLSearchParams({
    type: state.explore.type || "",
    q: state.explore.q || "",
    offset: String(offset),
    limit: String(state.explore.limit),
  });
  let data = null;
  try {
    const r = await fetch("/api/recommend/explore?" + params, { signal: ac.signal });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    data = await r.json();
  } catch (e) {
    if (e.name === "AbortError" || seq !== state.explore.seq) return;
    state.explore.loading = false;
    state.explore.error = "词群加载失败";
    renderExplore();
    return;
  }
  if (seq !== state.explore.seq || !state.explore.open) return;
  state.explore.loading = false;
  state.explore.abort = null;
  if (!data || !data.ready) {
    state.explore.error = data && data.building
      ? "词群池准备中，请稍后再试" : "词群池尚未准备";
    renderExplore();
    return;
  }
  const rows = Array.isArray(data.rows) ? data.rows : [];
  state.explore.rows = rows;
  state.explore.total = Number(data.total) || 0;
  state.explore.types = data.types || {};
  state.explore.live = !!data.live;
  state.explore.error = "";
  renderExplore();
  const body = $("#explore-body");
  if (body) body.scrollTop = state.explore.scrollTop || 0;
}

function renderExplore() {
  const view = $("#explore-view");
  if (!view || !state.explore.open) return;
  const sel = $("#explore-type");
  if (sel) {
    const types = state.explore.types || {};
    const keys = EXPLORE_TYPE_ORDER.filter((k) => types[k])
      .concat(Object.keys(types)
        .filter((k) => !EXPLORE_TYPE_ORDER.includes(k))
        .sort());
    const current = state.explore.type;
    sel.innerHTML = "";
    sel.appendChild(new Option("全部类型", ""));
    keys.forEach((k) => {
      sel.appendChild(new Option(`${exploreTypeLabel(k)}（${types[k]}）`, k));
    });
    if (current && keys.includes(current)) sel.value = current;
    else if (current && keys.length) state.explore.type = "";
  }
  const rows = state.explore.rows;
  const total = state.explore.total;
  const pages = Math.max(1, Math.ceil(total / state.explore.limit));
  const page = Math.min(state.explore.page, pages - 1);
  state.explore.page = page;
  const count = $("#explore-count");
  if (count) {
    count.textContent = state.explore.loading && !rows.length
      ? "载入中…"
      : state.explore.error && !rows.length
        ? "未就绪"
        : `第 ${page + 1} / ${pages} 页 · 共 ${total} 个词群`;
  }
  const body = $("#explore-body");
  if (!body) return;
  body.textContent = "";
  if (state.explore.error && !rows.length) {
    const note = document.createElement("div");
    note.className = "recommend-note";
    note.textContent = state.explore.error + "。";
    const retry = document.createElement("button");
    retry.className = "link-btn";
    retry.textContent = "重试";
    retry.onclick = () => loadExplorePage(true);
    note.appendChild(document.createTextNode(" "));
    note.appendChild(retry);
    body.appendChild(note);
  } else if (state.explore.loading && !rows.length) {
    const note = document.createElement("div");
    note.className = "recommend-note";
    note.textContent = "载入词群…";
    body.appendChild(note);
  } else if (!rows.length) {
    const note = document.createElement("div");
    note.className = "recommend-note";
    note.textContent = state.explore.type && state.explore.type !== "thesaurus"
      ? "当前类型下没有匹配的词群。"
      : "当前词池没有匹配的词群，实时类语查询也没有结果。";
    body.appendChild(note);
  } else {
    if (state.explore.live) {
      const note = document.createElement("div");
      note.className = "recommend-note";
      note.textContent = "当前词池没有该词，以下为已启用类语词典的实时结果。";
      body.appendChild(note);
    }
    rows.forEach((row) => {
      const seed = row.seed || {};
      const wrap = document.createElement("div");
      wrap.className = "explore-row";
      const head = document.createElement("div");
      head.className = "explore-row-head";
      const title = document.createElement("span");
      title.className = "explore-row-title";
      title.textContent = seed.word || "";
      head.appendChild(title);
      const n = document.createElement("span");
      n.className = "recommend-row-meta";
      n.textContent = `${(row.words || []).length} 个相关词`;
      head.appendChild(n);
      wrap.appendChild(head);
      const grid = document.createElement("div");
      grid.className = "recommend-cards";
      (row.words || []).forEach((w) => grid.appendChild(makeRecommendCard(w)));
      wrap.appendChild(grid);
      body.appendChild(wrap);
    });
  }
  const prev = $("#explore-prev");
  const next = $("#explore-next");
  const hint = $("#explore-foot-hint");
  if (prev) prev.disabled = page <= 0 || state.explore.loading;
  if (next) {
    next.disabled = page >= pages - 1 || state.explore.loading || !rows.length;
  }
  if (hint) {
    hint.textContent = rows.length
      ? `第 ${page + 1} / ${pages} 页 · 共 ${total} 个词群` : "";
  }
}

const exploreBtn = $("#recommend-explore");
if (exploreBtn) exploreBtn.onclick = openExplore;
const exploreClose = $("#explore-close");
if (exploreClose) exploreClose.onclick = () => closeExplore();
const explorePrev = $("#explore-prev");
if (explorePrev) {
  explorePrev.onclick = () => {
    if (state.explore.loading || state.explore.page <= 0) return;
    state.explore.page -= 1;
    state.explore.scrollTop = 0;
    loadExplorePage(false);
  };
}
const exploreNext = $("#explore-next");
if (exploreNext) {
  exploreNext.onclick = () => {
    if (state.explore.loading) return;
    const pages = Math.max(1, Math.ceil(state.explore.total / state.explore.limit));
    if (state.explore.page >= pages - 1) return;
    state.explore.page += 1;
    state.explore.scrollTop = 0;
    loadExplorePage(false);
  };
}
const exploreType = $("#explore-type");
if (exploreType) {
  exploreType.onchange = () => {
    state.explore.type = exploreType.value;
    loadExplorePage(true);
  };
}
const exploreQuery = $("#explore-query");
if (exploreQuery) {
  exploreQuery.addEventListener("input", () => {
    clearTimeout(state.explore.searchTimer);
    state.explore.searchTimer = setTimeout(() => {
      state.explore.q = exploreQuery.value.trim();
      loadExplorePage(true);
    }, 250);
  });
  exploreQuery.addEventListener("keydown", (e) => {
    if (e.key !== "Enter") return;
    e.preventDefault();
    clearTimeout(state.explore.searchTimer);
    state.explore.q = exploreQuery.value.trim();
    loadExplorePage(true);
  });
}

const recommendRefreshBtn = $("#recommend-refresh");
if (recommendRefreshBtn) {
  recommendRefreshBtn.onclick = () => {
    if (!state.recommend.ready || state.recommend.loading || state.recommend.building) return;
    state.ui.recommendRotation = (state.ui.recommendRotation || 0) + 1;
    saveUI();
    loadRecommendations();
  };
}
const recommendRebuildBtn = $("#recommend-rebuild");
if (recommendRebuildBtn) {
  recommendRebuildBtn.onclick = () => {
    state.recommend.autoTried = true;
    startRecommendJob();
  };
}
const recommendAnkiBtn = $("#recommend-anki");
if (recommendAnkiBtn) recommendAnkiBtn.onclick = exportRecommendAnki;
const recommendCloseBtn = $("#recommend-close");
if (recommendCloseBtn) recommendCloseBtn.onclick = closeRecommendShelf;

const recommendPeekRoot = recommendPeekEl();
if (recommendPeekRoot) {
  recommendPeekRoot.addEventListener("mouseenter", () => {
    clearTimeout(state.recommendPeek.hideTimer);
    state.recommendPeek.hideTimer = null;
  });
  recommendPeekRoot.addEventListener("mouseleave", () => scheduleHideRecommendPeek());
  recommendPeekRoot.addEventListener("click", (e) => e.stopPropagation());
}
document.addEventListener("scroll", (e) => {
  const t = e.target;
  if (t && t.closest && t.closest("#recommend-peek")) return;
  const el = recommendPeekEl();
  if (state.recommendPeek.showTimer
      || (el && !el.classList.contains("hidden"))) {
    hideRecommendPeek();
  }
}, true);
document.addEventListener("click", (e) => {
  const el = recommendPeekEl();
  if (!el || el.classList.contains("hidden")) return;
  if (e.target.closest && (e.target.closest("#recommend-peek") ||
      e.target.closest(".recommend-card"))) return;
  hideRecommendPeek();
});

/* Quick-filter chips were removed; advanced settings owns filtering. */
function renderEmptyState() {
  $("#empty-state").classList.add("hidden");
}

/* ---- results ---- */
let entrySeq = 0;
function escapeHtmlAttr(text) {
  return String(text == null ? "" : text)
    .replace(/&/g, "&amp;").replace(/"/g, "&quot;")
    .replace(/</g, "&lt;").replace(/>/g, "&gt;");
}
function makeSection(dictName, tags, via, entries, dict) {
  const items = (entries || []).map((e) =>
    typeof e === "string" ? { key: "", html: e } : e
  );
  const sec = document.createElement("div");
  sec.className = "dict-section";
  sec.dataset.resultKeys = items.map((e) => e.key).filter(Boolean).join("\u0001");
  const head = document.createElement("div");
  head.className = "dict-head";
  const name = document.createElement("span");
  name.className = "name";
  name.textContent = dictName;
  head.appendChild(name);
  tags.forEach((t) => {
    const s = document.createElement("span");
    s.className = "tag";
    const d = applyChipColor(s, t);
    s.textContent = d.label;
    head.appendChild(s);
  });
  if (via) {
    const v = document.createElement("span");
    v.className = "via";
    v.textContent = `活用还原：${via.word}（${via.trace.join(" → ")}）`;
    head.appendChild(v);
  }
  const arrow = document.createElement("span");
  arrow.className = "arrow";
  arrow.textContent = "▼";
  const copy = document.createElement("button");
  copy.className = "link-btn card-copy";
  copy.textContent = "复制";
  copy.title = "复制该词典释义文本";
  copy.onclick = (e) => {
    e.stopPropagation();
    copyFrame(iframe);
  };
  const anki = document.createElement("button");
  anki.className = "link-btn card-export";
  anki.textContent = "Anki";
  anki.title = "导出该卡片的词条到 Anki CSV/ZIP";
  anki.onclick = (e) => {
    e.stopPropagation();
    if (!dict) { toast("词典信息不可用"); return; }
    exportAnki(items, dict.id);
  };
  head.appendChild(copy);
  head.appendChild(anki);
  head.appendChild(arrow);
  const toggle = () => {
    sec.classList.toggle("collapsed");
    const collapsed = sec.classList.contains("collapsed");
    arrow.textContent = collapsed ? "▶" : "▼";
    head.setAttribute("aria-expanded", collapsed ? "false" : "true");
    if (!collapsed) {
      iframe.contentWindow.postMessage({ type: "remeasure" }, "*");
    }
    scheduleMasonry(sec.closest(".cluster"));
  };
  head.onclick = toggle;
  head.tabIndex = 0;
  head.setAttribute("role", "button");
  head.setAttribute("aria-expanded", "true");
  head.addEventListener("keydown", (e) => {
    if (e.key === "Enter" || e.key === " ") { e.preventDefault(); toggle(); }
  });
  const body = document.createElement("div");
  body.className = "dict-body";
  const iframe = document.createElement("iframe");
  iframe.setAttribute("sandbox", "allow-scripts");
  iframe.setAttribute("referrerpolicy", "no-referrer");
  iframe.setAttribute("title", dictName + " 释义");
  iframe.addEventListener("load", () => { iframe.dataset.loaded = "1"; });
  const wrapped = items.map((e) => {
    const id = "touitsu-anchor-" + (++entrySeq);
    e._id = id;
    return `<span class="entry-anchor" id="${id}"` +
      (e.key ? ` data-key="${escapeHtmlAttr(e.key)}"` : "") +
      `></span>${e.html}`;
  }).join("<hr>");
  iframe.srcdoc = buildFrameHtml(wrapped, dict);
  sec._entries = items;
  body.appendChild(iframe);
  sec.appendChild(head);
  const snippets = items.map((e) => e.content_snippet).filter(Boolean);
  if (snippets.length) {
    const hit = document.createElement("div");
    hit.className = "content-hit";
    snippets.forEach((text) => {
      const row = document.createElement("div");
      row.className = "content-hit-row";
      row.innerHTML = text;
      hit.appendChild(row);
    });
    sec.appendChild(hit);
  }
  sec.appendChild(body);
  return sec;
}

let searchSeq = 0;
function showSearchError(q, message, retryOpts) {
  const st = $("#status");
  st.textContent = "";
  const batch = retryOpts && retryOpts.batch;
  const prefix = batch
    ? `连续查词 ${batch.index + 1}/${batch.words.length}「${q}」` : "";
  const span = document.createElement("span");
  span.textContent = prefix
    ? `${prefix}查询失败：${message}` : `查询失败：${message}`;
  const retry = document.createElement("button");
  retry.className = "link-btn";
  retry.textContent = "重试";
  retry.onclick = () => doSearch(q, retryOpts || { record: true });
  st.append(span, retry);
}
function restoreScrollAfterRender(y, seq) {
  if (y == null) return;
  const restore = () => {
    if (seq !== searchSeq) return;
    window.scrollTo({ top: y, behavior: "instant" });
  };
  requestAnimationFrame(() => requestAnimationFrame(restore));
  setTimeout(restore, 90);
}
/* ---- 连续查词（batch） ----
 * A batch is a block of history entries plus parallel trail siblings. Only
 * the currently shown word is queried; the rest are opened through the
 * history arrows or the trail group. contexts keep history positions mapped
 * to exact trail node ids so repeated words do not focus the wrong node. */
let batchSeq = 0;

function historySegmentMatches(start, words) {
  const stack = state.history.stack;
  if (!words || !words.length || start < 0) return false;
  if (start + words.length > stack.length) return false;
  for (let i = 0; i < words.length; i++) {
    if (stack[start + i] !== words[i]) return false;
  }
  return true;
}

function findBatchSequenceStart(batch) {
  const len = batch.words.length;
  for (let start = 0; start + len <= state.history.stack.length; start++) {
    if (historySegmentMatches(start, batch.words)) return start;
  }
  return -1;
}

function batchStartContaining(batch, index) {
  const len = batch.words.length;
  for (let start = 0; start + len <= state.history.stack.length; start++) {
    if (index < start || index >= start + len) continue;
    if (historySegmentMatches(start, batch.words)) return start;
  }
  return -1;
}

function batchNavAt(index) {
  if (index < 0) return null;
  for (let k = state.batches.length - 1; k >= 0; k--) {
    const b = state.batches[k];
    let start = -1;
    if (index >= b.startIndex && index < b.startIndex + b.words.length &&
        historySegmentMatches(b.startIndex, b.words)) {
      start = b.startIndex;
    } else {
      start = batchStartContaining(b, index);
    }
    if (start < 0) {
      // History cap/truncation may have removed the whole block. Trailing
      // contexts whose sequence no longer exists are dropped.
      if (findBatchSequenceStart(b) < 0) state.batches.splice(k, 1);
      continue;
    }
    if (!b.ids[index - start]) continue;
    b.startIndex = start;
    return { batch: b, startIndex: start, offset: index - start };
  }
  return null;
}

function batchOptions(hit) {
  if (!hit) return null;
  const b = hit.batch;
  return {
    id: b.id,
    words: b.words,
    ids: b.ids,
    startIndex: hit.startIndex,
    index: hit.offset,
    nodeId: b.ids[hit.offset],
    word: b.words[hit.offset],
  };
}

function batchContextForNode(nodeId) {
  for (let k = state.batches.length - 1; k >= 0; k--) {
    const b = state.batches[k];
    const offset = b.ids.indexOf(nodeId);
    if (offset < 0) continue;
    let start = b.startIndex;
    if (!historySegmentMatches(start, b.words)) start = findBatchSequenceStart(b);
    if (start < 0) return null;
    b.startIndex = start;
    return { batch: b, startIndex: start, offset: offset };
  }
  return null;
}

function markBatchMiss(nodeId) {
  if (!nodeId) return;
  state.batchMisses.add(nodeId);
  renderTrailPopIfOpen();
}
function clearBatchMiss(nodeId) {
  if (!nodeId || !state.batchMisses.has(nodeId)) return;
  state.batchMisses.delete(nodeId);
  renderTrailPopIfOpen();
}

function batchPrefixText(batch, typed, used) {
  if (!batch) return "";
  const word = typed || batch.words[batch.index] || "";
  const matched = used && used !== word ? ` →「${used}」` : "";
  return `连续查词 ${batch.index + 1}/${batch.words.length}「${word}」${matched} · `;
}

function batchMissText(batch, typed) {
  const word = typed || batch.words[batch.index] || "";
  const head = `连续查词 ${batch.index + 1}/${batch.words.length}「${word}」未找到`;
  const next = batch.words[batch.index + 1];
  return next
    ? `${head}；按 → 查看「${next}」`
    : `${head}；本批结束，按 ← 回看`;
}

function startBatch(words) {
  if (typeof TouitsuTrail.pushBatch !== "function" ||
      typeof TouitsuHistory.pushMany !== "function") return false;
  const clean = (words || []).map((w) => String(w).trim()).filter(Boolean);
  if (clean.length < 2) return false;
  const parentId = state.trail.currentId;
  const batchId = "b" + (++batchSeq);
  const pushed = TouitsuTrail.pushBatch(state.trail, {
    parentId: parentId,
    words: clean,
    batchId: batchId,
    source: "连续查词",
  });
  if (pushed.ids.length !== clean.length) return false;
  state.trail = pushed.trail;
  const hm = TouitsuHistory.pushMany(state.history, clean);
  if (hm.startIndex < 0) return false;
  state.history = hm.hist;
  const ctx = {
    id: batchId,
    words: clean.slice(),
    startIndex: hm.startIndex,
    ids: pushed.ids.slice(),
  };
  state.batches.push(ctx);
  if (state.batches.length > 20) state.batches.shift();
  $("#query").value = clean[0];
  renderBreadcrumb();
  const batch = batchOptions({ batch: ctx, startIndex: hm.startIndex, offset: 0 });
  doSearch(clean[0], { record: false, keepScroll: true, batch: batch });
  return true;
}

async function doSearch(q, recordOrOpts = true, fromSelectionArg = false) {
  const opts = (recordOrOpts && typeof recordOrOpts === "object")
    ? { ...recordOrOpts }
    : { record: recordOrOpts !== false, fromSelection: !!fromSelectionArg };
  const record = opts.record !== false;
  const fromSelection = !!opts.fromSelection;
  const auto = !!opts.auto;
  const trim = !!opts.trim;
  const keepScroll = !!opts.keepScroll;
  const batch = opts.batch || null;
  if (!q) {
    renderEmptyState();
    return;
  }
  if (!auto && state.recommendOpen) {
    state.recommendOpen = false;
    renderRecommendShelf();
  }
  hideTrailPop();
  if (state.searchAbort) state.searchAbort.abort();
  const controller = new AbortController();
  state.searchAbort = controller;
  const seq = ++searchSeq;
  if (!auto) {
    cancelAutoSearch();
    clearTimeout(suggestTimer);
    suggestTimer = null;
    if (state.suggestAbort) { state.suggestAbort.abort(); state.suggestAbort = null; }
    hideSuggest();
    setResultsMuted(false);
    if (isInlineSuggest()) collapseSuggestForResults();
  }
  $("#empty-state").classList.add("hidden");
  clearContentIndexNote();
  const contentMode = state.ui.matchMode === "content";
  const params = new URLSearchParams({ q });
  if (state.ui.selectedTags.length) {
    params.set("tags", state.ui.selectedTags.join(","));
    // UI always uses union; tag_mode is kept only for old clients.
    params.set("tag_mode", "any");
  }
  applyScopeQuery(params);
  if (!contentMode) {
    params.set("mode", state.ui.matchMode);
    params.set("use_deinflect", state.ui.useDeinflect ? "true" : "false");
  } else {
    params.set("limit", "5");
  }
  if (trim) params.set("trim", "true");
  $("#status").textContent = auto ? "自动查询中…" : "查询中…";
  let data;
  try {
    const endpoint = contentMode ? "/api/search/content?" : "/api/lookup?";
    const r = await fetch(endpoint + params, { signal: controller.signal });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    data = await r.json();
  } catch (e) {
    if (e.name === "AbortError" || seq !== searchSeq) return;
    showSearchError(q, e.message || "服务未响应", batch
      ? { record: false, batch: batch, keepScroll: keepScroll, trailJump: true }
      : { record: true, batchFallback: !!opts.batchFallback, keepScroll: keepScroll });
    return;
  }
  if (seq !== searchSeq) return; // a newer search superseded this one
  if (state.searchAbort === controller) state.searchAbort = null;
  const results = data.results || [];
  const used = data.used_query || q;
  const missingIndex = data.missing_index || [];
  let batchHint = "";
  if (!results.length) {
    if (fromSelection) {
      toast(`未找到「${q}」`);
      $("#status").textContent = `未找到「${q}」`;
      renderContentIndexNote(missingIndex);
      return;
    }
    if (auto) {
      $("#status").textContent = "无自动结果，继续输入或回车查看";
      renderContentIndexNote(missingIndex);
      return;
    }
    if (!batch && record && !trim && !contentMode && opts.batchFallback &&
        $("#query").value.trim() === q && typeof TouitsuBatch !== "undefined") {
      const parsed = TouitsuBatch.parse(q);
      if (parsed.singleQuoted && parsed.words.length === 1) {
        // A lone quoted phrase: treat the quotes as batch syntax, not part
        // of the headword.
        $("#query").value = parsed.words[0];
        doSearch(parsed.words[0], {
          record: true, keepScroll: keepScroll,
          trailSource: opts.trailSource,
        });
        return;
      }
      if (parsed.words.length >= 2 && !parsed.overLimit) {
        if (startBatch(parsed.words)) return;
      } else if (parsed.overLimit) {
        batchHint = `检测到 ${parsed.words.length} 个词，超过 ${TouitsuBatch.MAX_WORDS} 个上限，请分批`;
      }
    }
    // A batch word with no hit stays in history/trail: the user can move on
    // with the forward arrow instead of losing the rest of the batch.
    if (batch) {
      renderResults({ query: q, results: [] });
      state.results = [];
      setResultsMuted(false);
      if (isInlineSuggest()) collapseSuggestForResults();
      renderSideIndex();
      renderContentIndexNote(missingIndex);
      $("#status").textContent = batchMissText(batch, q);
      markBatchMiss(batch.nodeId);
      renderNoResult(q);
      return;
    }
    renderResults({ query: q, results: [] });
    state.results = [];
    setResultsMuted(false);
    if (isInlineSuggest()) collapseSuggestForResults();
    renderSideIndex();
    renderContentIndexNote(missingIndex);
    const tried = data.tried && data.tried.length > 1
      ? `（尝试：${data.tried.join("、")}）` : "";
    const hint = batchHint ? `；${batchHint}` : "";
    $("#status").textContent = contentMode
      ? `正文未找到「${q}」${missingIndex.length ? "；部分词典索引未建立" : ""}`
      : `未找到「${q}」${tried}${hint}`;
    renderNoResult(q);
    return;
  }
  const scrollY = keepScroll ? window.scrollY : null;
  if (record && !batch) {
    state.ui.recents = TouitsuState.pushRecent(state.ui.recents, used);
    state.history = TouitsuHistory.push(state.history, used);
    state.trail = TouitsuTrail.push(state.trail, {
      word: used,
      source: opts.trailSource || (fromSelection && q !== used ? q : ""),
      kind: fromSelection ? "selection" : "lookup",
    });
    saveUI();
    renderRecents();
    renderBreadcrumb();
  } else if (batch) {
    // The batch block/history/trail were written before the first request;
    // only recents follow what was actually displayed.
    if (batch.nodeId) clearBatchMiss(batch.nodeId);
    state.ui.recents = TouitsuState.pushRecent(state.ui.recents, q);
    saveUI();
    renderRecents();
  } else if (!auto && !opts.trailJump) {
    state.trail = TouitsuTrail.focus(state.trail, used);
    renderTrailPopIfOpen();
  }
  if (!batch && used !== q) $("#query").value = used;
  // A new query starts with the first screenful; "load more" only grows the
  // window for the same result set.
  state.resultLimit = resultPageSize();
  renderResults(data);
  state.results = results;
  state.lastQuery = used;
  renderSideIndex();
  renderContentIndexNote(missingIndex);
  renderPitch(used, seq);
  const currentQuery = $("#query").value.trim();
  const committed = batch ? currentQuery === q : currentQuery === used;
  if (isInlineSuggest() && committed) collapseSuggestForResults();
  if (auto && !isInlineSuggest()) hideSuggest();
  if (!isInlineSuggest() || committed) setResultsMuted(false);
  const dictCount = new Set(results.map((r) => r.dict_id)).size;
  const tried = data.tried && data.tried.length > 1 ? `（尝试：${data.tried.join("、")}）` : "";
  const errText = data.errors && data.errors.length
    ? `；${data.errors.length} 部词典读取失败` : "";
  const trimmed = data.trimmed_from && used !== q
    ? `已按 ${data.token_source === "fallback" ? "空白/字符" : "UniDic 短单位"}缩减为「${used}」；`
    : "";
  const batchText = batchPrefixText(batch, q, used);
  if (contentMode) {
    const missingText = missingIndex.length ? `；${missingIndex.length} 部正文索引未建立` : "";
    const shortText = data.short_query ? "（1–2 字使用较慢的回退扫描）" : "";
    $("#status").textContent =
      `正文命中 ${results.length} 条，来自 ${dictCount} 部词典${missingText}${shortText}${errText}`;
  } else {
    $("#status").textContent =
      `${batchText}${trimmed}共 ${results.length} 条结果，来自 ${dictCount} 部词典 ${tried}${errText}`;
  }
  restoreScrollAfterRender(scrollY, seq);
}

function resultPageSize() {
  return (window.TouitsuResultPage && TouitsuResultPage.PAGE_SIZE) || 40;
}
function resultPageNext(current, total) {
  if (window.TouitsuResultPage && TouitsuResultPage.nextLimit) {
    return TouitsuResultPage.nextLimit(current, total, resultPageSize());
  }
  return Math.min(total || 0, current + resultPageSize());
}
function visibleResults(results) {
  const all = Array.isArray(results) ? results : [];
  if (window.TouitsuResultPage && TouitsuResultPage.prefixByKey) {
    return TouitsuResultPage.prefixByKey(all, state.resultLimit);
  }
  return all.slice(0, state.resultLimit);
}
function appendResultMore(all, shown) {
  if (shown >= all.length) return;
  const foot = document.createElement("div");
  foot.className = "result-more";
  const btn = document.createElement("button");
  btn.className = "primary-btn";
  btn.textContent = `加载更多（已显示 ${shown} / ${all.length} 条）`;
  btn.onclick = () => {
    // A whole shared word group can push the rendered count past the numeric
    // limit. Grow from what is actually visible so the next click always
    // reaches a new key instead of re-rendering the same groups.
    state.resultLimit = resultPageNext(
      Math.max(state.resultLimit, shown), all.length
    );
    renderResults(state.lastResultData);
  };
  foot.appendChild(btn);
  $("#results").appendChild(foot);
}

function renderResults(data) {
  state.lastResultData = data;
  const allResults = data.results || [];
  const pageResults = visibleResults(allResults);
  $("#results").innerHTML = "";
  $("#fold-all").textContent = "全部收起";
  if (state.ui.resultView === "graph") {
    renderGraph({ ...data, results: pageResults });
    appendResultMore(allResults, pageResults.length);
    return;
  }
  if (state.ui.resultView === "cluster") {
    TouitsuLibrary.clusterResults(pageResults).forEach((cl) => {
      const wrap = document.createElement("div");
      wrap.className = "cluster" + (cl.shared ? " shared" : "");
      wrap.dataset.key = cl.key;
      const head = document.createElement("div");
      head.className = "cluster-head";
      head.tabIndex = 0;
      head.setAttribute("role", "button");
      head.setAttribute("aria-expanded", "true");
      const k = document.createElement("span");
      k.className = "cluster-key";
      k.lang = "ja";
      k.textContent = cl.key;
      head.appendChild(k);
      if (cl.shared) {
        const b = document.createElement("span");
        b.className = "cluster-badge";
        const dictCount = new Set(cl.items.map((r) => r.dict_id)).size;
        b.textContent = `共享词条 · ${cl.items.length} 条 / ${dictCount} 部`;
        head.appendChild(b);
      }
      const arrow = document.createElement("span");
      arrow.className = "arrow";
      arrow.textContent = "▼";
      head.appendChild(arrow);
      const toggle = () => {
        wrap.classList.toggle("collapsed");
        const collapsed = wrap.classList.contains("collapsed");
        arrow.textContent = collapsed ? "▶" : "▼";
        head.setAttribute("aria-expanded", collapsed ? "false" : "true");
        if (!collapsed) scheduleMasonry(wrap);
      };
      head.onclick = toggle;
      head.addEventListener("keydown", (e) => {
        if (e.key === "Enter" || e.key === " ") { e.preventDefault(); toggle(); }
      });
      wrap.appendChild(head);
      const body = document.createElement("div");
      body.className = "cluster-body"
        + (state.ui.masonryMode === "column" ? " masonry-column" : "");
      body.style.setProperty("--cluster-cols", String(Math.min(3, cl.items.length)));
      cl.items.forEach((r) =>
        body.appendChild(makeSection(
          r.dict_name, r.tags, r.matched_via,
          [{ key: r.key, html: r.html, content_snippet: r.content_snippet }],
          dictById(r.dict_id)
        ))
      );
      wrap.appendChild(body);
      $("#results").appendChild(wrap);
      scheduleMasonry(wrap);
    });
  } else {
    const byDict = new Map();
    pageResults.forEach((r) => {
      if (!byDict.has(r.dict_id)) byDict.set(r.dict_id, { ...r, entries: [] });
      byDict.get(r.dict_id).entries.push({
        key: r.key, html: r.html, content_snippet: r.content_snippet,
      });
    });
    let idx = 0;
    byDict.forEach((d) => {
      const sec = makeSection(d.dict_name, d.tags, d.matched_via, d.entries, dictById(d.dict_id));
      if (idx >= 3) {
        sec.classList.add("collapsed");
        const countTag = document.createElement("span");
        countTag.className = "hint";
        countTag.textContent = `${d.entries.length} 条 · 点击展开`;
        sec.querySelector(".dict-head").insertBefore(countTag, sec.querySelector(".card-copy"));
        sec.querySelector(".arrow").textContent = "▶";
        sec.querySelector(".dict-head").setAttribute("aria-expanded", "false");
      }
      $("#results").appendChild(sec);
      idx++;
    });
  }
  appendResultMore(allResults, pageResults.length);
}

/* ---- word-level side index (current results only) ---- */
function sideIndexKeys() {
  return TouitsuResultIndex.uniqueKeys(state.results);
}
function renderSideIndex() {
  const nav = $("#side-index");
  if (!nav) return;
  const keys = sideIndexKeys();
  const searchVisible = !$("#view-search").classList.contains("hidden");
  // The word index belongs to the side-by-side reading surface only.
  // List and graph views have different navigation models and stay clean.
  const show = searchVisible
    && state.ui.resultView === "cluster"
    && TouitsuResultIndex.shouldShow(keys.length);
  nav.classList.toggle("hidden", !show);
  if (!show) {
    state.sideIndexKey = "";
    return;
  }
  nav.classList.toggle("collapsed", !!state.ui.sideIndexCollapsed);
  $("#side-index-handle").setAttribute("aria-expanded", state.ui.sideIndexCollapsed ? "false" : "true");
  if (!state.sideIndexKey || keys.indexOf(state.sideIndexKey) < 0) {
    state.sideIndexKey = keys[0];
  }
  $("#side-index-count").textContent = keys.length + " 个词";
  const list = $("#side-index-list");
  list.innerHTML = "";
  keys.forEach((key) => {
    const b = document.createElement("button");
    b.className = "side-index-item" + (state.sideIndexKey === key ? " on" : "");
    b.lang = "ja";
    // The trailing mark keeps the right-aligned word visually attached to
    // the edge without drawing a panel/box over the entry text.
    b.textContent = key + "-";
    b.dataset.key = key;
    b.onclick = () => jumpToResultKey(key);
    list.appendChild(b);
  });
  updateSideIndexActive(state.sideIndexKey, { scrollList: false });
  scheduleSideIndexSpy();
}

function updateSideIndexActive(key, opts = {}) {
  if (!key || state.ui.resultView === "graph") return;
  const keys = sideIndexKeys();
  if (keys.indexOf(key) < 0) return;
  state.sideIndexKey = key;
  const list = $("#side-index-list");
  if (!list) return;
  const item = [...list.querySelectorAll(".side-index-item")].find((b) => b.dataset.key === key);
  list.querySelectorAll(".side-index-item").forEach((b) => {
    b.classList.toggle("on", b === item);
  });
  if (!item || opts.scrollList === false) return;
  // Scroll only the index itself; scrollIntoView would also move the page.
  const lr = list.getBoundingClientRect();
  const ir = item.getBoundingClientRect();
  if (ir.top < lr.top) list.scrollTop += ir.top - lr.top - 4;
  else if (ir.bottom > lr.bottom) list.scrollTop += ir.bottom - lr.bottom + 4;
}

function setSideIndexCollapsed(collapsed) {
  state.ui.sideIndexCollapsed = !!collapsed;
  saveUI();
  const nav = $("#side-index");
  if (!nav) return;
  nav.classList.toggle("collapsed", !!collapsed);
  $("#side-index-handle").setAttribute("aria-expanded", collapsed ? "false" : "true");
  $("#side-index-handle").title = collapsed ? "展开本页单词索引" : "收起本页单词索引";
  if (!collapsed) scheduleSideIndexSpy();
}

function activeListSection() {
  const consoleEl = $("#search-console");
  const threshold = (consoleEl ? consoleEl.getBoundingClientRect().bottom : 0) + 8;
  let best = null;
  let bestTop = -Infinity;
  document.querySelectorAll("#results .dict-section").forEach((el) => {
    const r = el.getBoundingClientRect();
    if (r.top <= threshold && r.bottom > 0 && r.top > bestTop) {
      best = el;
      bestTop = r.top;
    }
  });
  return best;
}

function currentSideIndexKeyFromViewport() {
  if (state.ui.resultView === "graph") return "";
  if (state.ui.resultView === "list") {
    const best = activeListSection() || document.querySelector("#results .dict-section");
    return best
      ? (best._visibleKey
        || (best.dataset.resultKeys || "").split("\u0001")[0]
        || "")
      : "";
  }
  const consoleEl = $("#search-console");
  const threshold = (consoleEl ? consoleEl.getBoundingClientRect().bottom : 0) + 8;
  let best = null;
  let bestTop = -Infinity;
  document.querySelectorAll("#results .cluster[data-key]").forEach((el) => {
    const r = el.getBoundingClientRect();
    if (r.top <= threshold && r.bottom > 0 && r.top > bestTop) {
      best = el;
      bestTop = r.top;
    }
  });
  if (best) return best.dataset.key || "";
  const first = document.querySelector("#results .cluster[data-key]");
  return first ? first.dataset.key || "" : "";
}

let sideIndexSpyRaf = 0;
function scheduleSideIndexSpy() {
  if (sideIndexSpyRaf) return;
  sideIndexSpyRaf = requestAnimationFrame(() => {
    sideIndexSpyRaf = 0;
    const nav = $("#side-index");
    if (!nav || nav.classList.contains("hidden")) return;
    if ((state.sideIndexJumpUntil || 0) > performance.now()) return;
    const key = currentSideIndexKeyFromViewport();
    if (key) updateSideIndexActive(key);
  });
}
window.addEventListener("scroll", scheduleSideIndexSpy, { passive: true });

function instantScrollTo(el) {
  if (!el) return;
  // Avoid CSS scroll-margin guesses: the console can be expanded, compact,
  // or manually collapsed, so use its actual bottom edge as the reading line.
  const consoleEl = $("#search-console");
  const top = window.scrollY + el.getBoundingClientRect().top
    - ((consoleEl ? consoleEl.getBoundingClientRect().bottom : 0) + 16);
  window.scrollTo({ top: Math.max(0, top), behavior: "instant" });
}

function postEntryScroll(frame, entryId) {
  if (!frame || !entryId || !frame.contentWindow) return;
  const send = () => frame.contentWindow.postMessage(
    { type: "scroll-entry", id: entryId }, "*"
  );
  send();
  // A just-created srcdoc frame may not have registered its bridge yet. The
  // one-shot load listener keeps the word jump working without polling.
  if (frame.dataset.loaded !== "1") {
    frame.addEventListener("load", send, { once: true });
  }
}

function jumpToResultKey(key) {
  // The side index covers the full result set. If the target word is beyond
  // the rendered window, grow the window (and re-render) before scrolling.
  const all = (state.lastResultData && state.lastResultData.results) || state.results || [];
  if (all.some((r) => r.key === key) && !visibleResults(all).some((r) => r.key === key)) {
    const index = all.findIndex((r) => r.key === key);
    if (index >= 0) {
      state.resultLimit = Math.max(state.resultLimit + 1, index + 1);
      renderResults(state.lastResultData || { query: state.lastQuery, results: all });
    }
  }
  updateSideIndexActive(key);
  // Let the programmatic scroll settle before auto compact changes the
  // reading line; otherwise a jump can land under the console and the
  // scroll-spy immediately highlights the next section.
  state.compactSuppressUntil = performance.now() + 900;
  state.sideIndexJumpUntil = performance.now() + 900;
  const target = [...document.querySelectorAll("#results .cluster[data-key], #results .graph-dict[data-key]")]
    .find((el) => el.dataset.key === key);
  if (target) {
    const expand = target.classList.contains("cluster") && target.classList.contains("collapsed");
    if (expand) {
      const head = target.querySelector(".cluster-head");
      if (head) head.click();
    }
    // Expanding changes the offset; wait two frames, then jump without the
    // long smooth animation that made the target look "missed".
    if (expand) requestAnimationFrame(() => requestAnimationFrame(() => instantScrollTo(target)));
    else instantScrollTo(target);
    return;
  }

  const sections = [...document.querySelectorAll("#results .dict-section")];
  for (const sec of sections) {
    const keys = (sec.dataset.resultKeys || "").split("\u0001");
    const i = keys.indexOf(key);
    if (i < 0) continue;
    const expand = sec.classList.contains("collapsed");
    if (expand) {
      sec.classList.remove("collapsed");
      const arrow = sec.querySelector(".dict-head .arrow");
      if (arrow) arrow.textContent = "▼";
      const head = sec.querySelector(".dict-head");
      if (head) head.setAttribute("aria-expanded", "true");
    }
    const entries = sec._entries || [];
    const entry = entries.find((e) => e.key === key);
    // A list section can contain many entries; the parent scroll spy would
    // otherwise fall back to the section's old first entry before the iframe
    // reports its new topmost anchor.
    sec._visibleKey = key;
    const frame = sec.querySelector("iframe");
    const go = () => {
      instantScrollTo(sec);
      if (entry && entry._id) postEntryScroll(frame, entry._id);
    };
    if (expand) requestAnimationFrame(() => requestAnimationFrame(go));
    else go();
    return;
  }
}
$("#side-index-close").onclick = () => setSideIndexCollapsed(true);
$("#side-index-handle").onclick = () => setSideIndexCollapsed(false);

const _masonryQueue = new Set();
let _masonryRaf = null;
function scheduleMasonry(cluster) {
  if (!cluster || state.ui.masonryMode === "column") return;
  _masonryQueue.add(cluster);
  if (_masonryRaf) return;
  _masonryRaf = requestAnimationFrame(() => {
    _masonryRaf = null;
    const items = [..._masonryQueue];
    _masonryQueue.clear();
    items.forEach(layoutCluster);
  });
}
function layoutCluster(cluster) {
  const body = cluster.querySelector(".cluster-body");
  if (!body || body.offsetParent === null) return;
  const sections = [...body.querySelectorAll(".dict-section")];
  const cols = TouitsuMasonry.columnsForWidth(body.clientWidth, 320, 3);
  body.style.setProperty("--cluster-cols", String(cols));
  sections.forEach((sec) => {
    const h = sec.getBoundingClientRect().height;
    sec.style.setProperty("--row-span", String(TouitsuMasonry.spanForHeight(h, 8, 12)));
  });
  if (!cluster._masonryRo && window.ResizeObserver) {
    cluster._masonryRo = new ResizeObserver(() => scheduleMasonry(cluster));
    sections.forEach((sec) => cluster._masonryRo.observe(sec));
  }
}
window.addEventListener("resize", () => {
  document.querySelectorAll(".cluster").forEach(scheduleMasonry);
});

async function renderPitch(q, seq) {
  const strip = $("#pitch-strip");
  let data;
  try {
    data = await (await fetch("/api/pitch?q=" + encodeURIComponent(q))).json();
  } catch {
    return;
  }
  if (seq !== searchSeq) return;
  strip.innerHTML = "";
  const usable = (data.morphemes || []).filter((m) => m.nucleus != null && m.pron);
  if (!data.available || !usable.length) {
    strip.classList.add("hidden");
    return;
  }
  strip.classList.remove("hidden");
  usable.forEach((m) => {
    const morae = TouitsuPitch.splitMorae(m.pron);
    const pattern = TouitsuPitch.pitchPattern(morae.length, m.nucleus);
    const label = TouitsuPitch.typeLabel(morae.length, m.nucleus);
    const word = document.createElement("div");
    word.className = "pitch-word";
    word.lang = "ja";
    const row = document.createElement("div");
    row.className = "pitch-morae";
    morae.forEach((mo, i) => {
      const cell = document.createElement("span");
      cell.className = "pitch-mora " + (pattern[i] === "H" ? "h" : "l");
      if (m.nucleus > 0 && i === m.nucleus - 1) cell.classList.add("nucleus");
      cell.textContent = mo;
      row.appendChild(cell);
    });
    word.appendChild(row);
    const meta = document.createElement("span");
    meta.className = "pitch-meta";
    meta.textContent = `${m.surface}・${label}型 [${m.nucleus}]`;
    word.appendChild(meta);
    strip.appendChild(word);
  });
}

function showGraphTip(evt, d) {
  const tip = $("#graph-tip");
  tip.innerHTML = "";
  const name = document.createElement("div");
  name.className = "tip-name";
  name.textContent = d.name;
  const key = document.createElement("div");
  key.className = "tip-key";
  key.textContent = d.key;
  const snip = document.createElement("div");
  snip.className = "tip-snip";
  snip.textContent = String(d.snippet || "").slice(0, 60);
  tip.append(name, key, snip);
  tip.classList.remove("hidden");
  tip.style.left = evt.clientX + 12 + "px";
  tip.style.top = evt.clientY + 12 + "px";
}
function hideGraphTip() {
  $("#graph-tip").classList.add("hidden");
}
function openEntryPanel(d) {
  $("#entry-panel-title").textContent = d.name + " · " + d.key;
  const f = $("#entry-panel-frame");
  f.setAttribute("sandbox", "allow-scripts");
  f.setAttribute("referrerpolicy", "no-referrer");
  f.srcdoc = buildFrameHtml(d.html, dictById(d.dict_id));
  $("#entry-panel").classList.remove("hidden");
  $("#entry-panel-close").focus();
}
function closeEntryPanel() {
  $("#entry-panel").classList.add("hidden");
}
let _measureCtx = null;
function measureLabel(text) {
  if (!_measureCtx) _measureCtx = document.createElement("canvas").getContext("2d");
  _measureCtx.font = "12px " + getComputedStyle(document.body).fontFamily;
  return _measureCtx.measureText(text).width;
}
function renderGraph(data) {
  (() => {
    const NS = "http://www.w3.org/2000/svg";
    const cap = 12;
    const g = TouitsuGraph.radialLayout(data.results, state.tagRegistry, {
      query: data.query, cap: 6,
      measureWidth: (t) => measureLabel((t || "").slice(0, cap)),
    });
    const svg = document.createElementNS(NS, "svg");
    svg.setAttribute("viewBox", `0 0 ${g.width} ${g.height}`);
    svg.setAttribute("class", "graph-svg");
    const pos = { center: [g.cx, g.cy] };
    g.categories.forEach((c) => {
      pos["cat:" + c.tag] = [c.x, c.y];
      c.dicts.forEach((d, j) => (pos["dict:" + d.dict_id + ":" + j] = [d.x, d.y]));
    });
    g.edges.forEach((e) => {
      const a = pos[e.from], b = pos[e.to];
      if (!a || !b) return;
      const ln = document.createElementNS(NS, "line");
      ln.setAttribute("x1", a[0]); ln.setAttribute("y1", a[1]);
      ln.setAttribute("x2", b[0]); ln.setAttribute("y2", b[1]);
      ln.setAttribute("class", "graph-edge");
      svg.appendChild(ln);
    });
    const mkNode = (x, y, r, cls, fill) => {
      const c = document.createElementNS(NS, "circle");
      c.setAttribute("cx", x); c.setAttribute("cy", y); c.setAttribute("r", r);
      c.setAttribute("class", cls);
      if (fill) c.setAttribute("fill", fill);
      return c;
    };
    const mkText = (x, y, text, cls) => {
      const t = document.createElementNS(NS, "text");
      t.setAttribute("x", x); t.setAttribute("y", y);
      t.setAttribute("class", cls);
      t.textContent = text;
      return t;
    };
    svg.appendChild(mkNode(g.cx, g.cy, 30, "graph-center"));
    svg.appendChild(mkText(g.cx, g.cy + 4, g.query.slice(0, 6), "graph-center-label"));
    g.categories.forEach((c) => {
      svg.appendChild(mkNode(c.x, c.y, 20, "graph-cat", c.color));
      svg.appendChild(mkText(c.x, c.y + 4, c.label, "graph-cat-label"));
      c.dicts.forEach((d) => {
        const grp = document.createElementNS(NS, "g");
        grp.setAttribute("class", "graph-dict");
        grp.dataset.key = d.key;
        grp.appendChild(mkNode(d.x, d.y, 12, "graph-dict-node"));
        const lbl = d.key.length > cap ? d.key.slice(0, cap) + "…" : d.key;
        grp.appendChild(mkText(d.x, d.y - 16, lbl, "graph-dict-label"));
        grp.addEventListener("mousemove", (e) => showGraphTip(e, d));
        grp.addEventListener("mouseleave", hideGraphTip);
        grp.addEventListener("click", () => { hideGraphTip(); openEntryPanel(d); });
        svg.appendChild(grp);
      });
      if (c.aggregate) {
        const a = c.aggregate;
        svg.appendChild(mkNode(a.x, a.y, 14, "graph-aggregate"));
        svg.appendChild(mkText(a.x, a.y + 4, "+" + a.count, "graph-aggregate-label"));
      }
    });
    const wrap = document.createElement("div");
    wrap.className = "graph-wrap";
    wrap.appendChild(svg);
    const hint = document.createElement("div");
    hint.className = "hint";
    hint.textContent = "星图：中心=查询词，第一圈=分类，第二圈=词条；悬停看摘要，点击进完整词条。";
    wrap.appendChild(hint);
    $("#results").appendChild(wrap);
  })();
}
$("#entry-panel-close").onclick = closeEntryPanel;

function renderNoResult(q) {
  const box = document.createElement("div");
  box.className = "no-result";
  const h = document.createElement("div");
  h.className = "empty-h";
  h.textContent = "没找到？试试放宽条件：";
  box.appendChild(h);
  const row = document.createElement("div");
  row.className = "empty-row";
  const mk = (label, fn) => {
    const b = document.createElement("button");
    b.className = "chip";
    b.textContent = label;
    b.onclick = fn;
    row.appendChild(b);
  };
  if (state.ui.selectedTags.length)
    mk("清空标签", () => {
      state.ui.selectedTags = [];
      saveUI(); renderChips(); renderSelectedBar(); doSearch(q, false);
    });
  if (state.ui.matchMode !== "full")
    mk("切到智能模式", () => {
      state.ui.matchMode = "full";
      saveUI(); renderMatchMode(); doSearch(q, false);
    });
  if (state.ui.group || state.ui.dictFilter)
    mk("扩大词典范围", () => {
      state.ui.group = "";
      state.ui.dictFilter = "";
      $("#group-select").value = "";
      saveUI(); doSearch(q, false);
    });
  mk("查相近词（前方匹配）", () => {
    state.ui.matchMode = "prefix";
    saveUI(); renderMatchMode(); doSearch(q.slice(0, 2), false);
  });
  box.appendChild(row);
  $("#results").appendChild(box);
}

let trailReturnFocus = null;

function renderBreadcrumb() {
  const trail = $("#breadcrumb");
  if (!trail) return;
  trail.innerHTML = "";
  state.history.stack.forEach((w, i) => {
    const current = i === state.history.index;
    const b = document.createElement("button");
    b.className = "crumb" + (current ? " current" : "");
    b.title = current ? "查看本次查词轨迹" : "回到：" + w;
    const word = document.createElement("span");
    word.className = "crumb-word";
    if (w !== EXPLORE_LABEL) word.lang = "ja";
    word.textContent = w;
    b.appendChild(word);
    if (current) {
      const caret = document.createElement("span");
      caret.className = "crumb-caret";
      caret.setAttribute("aria-hidden", "true");
      caret.textContent = "▾";
      b.appendChild(caret);
      b.onclick = (e) => { e.stopPropagation(); toggleTrailPop(); };
    } else {
      b.onclick = () => {
        hideTrailPop(false);
        state.history = { stack: state.history.stack, index: i };
        if (w === EXPLORE_LABEL) {
          state.trail = TouitsuTrail.focus(state.trail, w);
          renderBreadcrumb();
          showExploreFromHistory();
          return;
        }
        if (state.explore.open) {
          closeExplore({ restoreFocus: false, keepHistory: true });
        }
        const hit = batchNavAt(i);
        const batch = batchOptions(hit);
        if (hit) state.trail = TouitsuTrail.focusId(state.trail, hit.batch.ids[hit.offset]);
        else state.trail = TouitsuTrail.focus(state.trail, w);
        $("#query").value = w;
        renderBreadcrumb();
        doSearch(w, {
          record: false, keepScroll: true, trailJump: true,
          batch: batch || undefined,
        });
      };
    }
    trail.appendChild(b);
    if (i < state.history.stack.length - 1) {
      const sep = document.createElement("span");
      sep.className = "crumb-sep";
      sep.textContent = "›";
      trail.appendChild(sep);
    }
  });
  // Mobile keeps the breadcrumb on one scrollable line; make sure the
  // current word (and its trail caret) is visible after a batch jump.
  requestAnimationFrame(() => {
    if (trail.scrollWidth <= trail.clientWidth) return;
    const current = trail.querySelector(".crumb.current");
    if (!current) return;
    const cr = current.getBoundingClientRect();
    const tr = trail.getBoundingClientRect();
    trail.scrollLeft += (cr.left + cr.width / 2) - (tr.left + tr.width / 2);
  });
  updateFloatNav();
  renderTrailPopIfOpen();
}

function positionTrailPop() {
  const el = $("#trail-pop");
  const crumb = document.querySelector("#breadcrumb .crumb.current");
  if (!el || !crumb) return;
  const r = crumb.getBoundingClientRect();
  const w = el.offsetWidth, h = el.offsetHeight;
  el.style.left = Math.max(8, Math.min(r.left, window.innerWidth - w - 8)) + "px";
  el.style.top = Math.max(8, Math.min(r.bottom + 6, window.innerHeight - h - 8)) + "px";
}

function renderTrailPop() {
  const list = $("#trail-list");
  if (!list) return;
  list.textContent = "";
  const rows = TouitsuTrail.ordered(state.trail);
  if (!rows.length) {
    const empty = document.createElement("div");
    empty.className = "trail-empty";
    empty.textContent = "本次会话还没有查词记录。";
    list.appendChild(empty);
    return;
  }
  const batchCounts = {};
  rows.forEach((n) => {
    if (n.batchId) batchCounts[n.batchId] = (batchCounts[n.batchId] || 0) + 1;
  });
  const batchHeads = {};
  rows.forEach((n) => {
    if (n.batchId && !batchHeads[n.batchId]) {
      batchHeads[n.batchId] = true;
      const head = document.createElement("div");
      head.className = "trail-batch-head";
      head.style.paddingLeft = (8 + n.depth * 14) + "px";
      head.textContent = `连续查词 · ${batchCounts[n.batchId]} 个`;
      list.appendChild(head);
    }
    const miss = state.batchMisses.has(n.id);
    const b = document.createElement("button");
    b.type = "button";
    b.className = "trail-node" + (n.id === state.trail.currentId ? " on" : "") +
      (miss ? " trail-miss" : "");
    b.style.paddingLeft = (8 + n.depth * 14) + "px";
    b.textContent = (n.depth ? "↳ " : "") + n.word;
    if (n.source && n.source !== n.word && !n.batchId) {
      const s = document.createElement("span");
      s.className = "trail-source";
      s.textContent = "来自 " + n.source;
      b.appendChild(s);
    }
    if (miss) {
      const m = document.createElement("span");
      m.className = "trail-miss-tag";
      m.textContent = "未找到";
      b.appendChild(m);
    }
    b.title = n.kind === "explore"
      ? "类语探索模式" : (n.source ? "来自 " + n.source : "本次查询");
    b.onclick = () => jumpTrailNode(n);
    list.appendChild(b);
  });
}

function renderTrailPopIfOpen() {
  const el = $("#trail-pop");
  if (!el || el.classList.contains("hidden")) return;
  renderTrailPop();
  positionTrailPop();
}

function toggleTrailPop(force) {
  const el = $("#trail-pop");
  if (!el) return;
  const open = typeof force === "boolean"
    ? force : el.classList.contains("hidden");
  if (!open) { hideTrailPop(); return; }
  trailReturnFocus = document.querySelector("#breadcrumb .crumb.current")
    || document.activeElement;
  renderTrailPop();
  el.classList.remove("hidden");
  positionTrailPop();
  requestAnimationFrame(() => {
    const on = $("#trail-list .trail-node.on") || $("#trail-list .trail-node");
    if (on) on.focus({ preventScroll: true });
  });
}

function hideTrailPop(restoreFocus = true) {
  const el = $("#trail-pop");
  if (!el || el.classList.contains("hidden")) return;
  const wasInside = el.contains(document.activeElement);
  el.classList.add("hidden");
  const target = trailReturnFocus
    || document.querySelector("#breadcrumb .crumb.current");
  if ((restoreFocus || wasInside) && target && document.contains(target)) {
    try { target.focus({ preventScroll: true }); } catch {}
  }
  trailReturnFocus = null;
}

function jumpTrailNode(node) {
  hideTrailPop(false);
  state.trail = TouitsuTrail.focusId(state.trail, node.id);
  if (node.kind === "explore" || node.word === EXPLORE_LABEL) {
    let idx = -1;
    for (let i = state.history.stack.length - 1; i >= 0; i--) {
      if (state.history.stack[i] === EXPLORE_LABEL) { idx = i; break; }
    }
    if (idx >= 0) state.history = { stack: state.history.stack, index: idx };
    else state.history = TouitsuHistory.push(state.history, EXPLORE_LABEL);
    renderBreadcrumb();
    showExploreFromHistory();
    return;
  }
  let idx = -1;
  let batch = null;
  if (node.batchId) {
    const hit = batchContextForNode(node.id);
    if (hit) {
      idx = hit.startIndex + hit.offset;
      batch = batchOptions(hit);
    }
  }
  if (idx >= 0 && batch) {
    // Moving inside a batch is not a new branch: keep the forward words.
    state.history = { stack: state.history.stack, index: idx };
  } else {
    for (let i = state.history.stack.length - 1; i >= 0; i--) {
      if (state.history.stack[i] === node.word) { idx = i; break; }
    }
    if (idx >= 0) {
      state.history = { stack: state.history.stack.slice(0, idx + 1), index: idx };
    } else {
      state.history = TouitsuHistory.push(state.history, node.word);
    }
  }
  $("#query").value = node.word;
  renderBreadcrumb();
  doSearch(node.word, {
    record: false, keepScroll: true, trailJump: true,
    batch: batch || undefined,
  });
}

$("#trail-close").onclick = () => hideTrailPop();
document.addEventListener("mousedown", (e) => {
  const el = $("#trail-pop");
  if (!el || el.classList.contains("hidden")) return;
  if (e.target.closest && e.target.closest("#trail-pop, #breadcrumb .crumb.current")) return;
  hideTrailPop(false);
});
window.addEventListener("scroll", () => hideTrailPop(false), { passive: true });
function navTarget(delta) {
  if (delta < 0) return TouitsuHistory.canBack(state.history)
    ? state.history.stack[state.history.index - 1] : "";
  return TouitsuHistory.canForward(state.history)
    ? state.history.stack[state.history.index + 1] : "";
}
function updateFloatNav() {
  const bar = $("#nav-float");
  if (!bar) return;
  const searchVisible = !$("#view-search").classList.contains("hidden");
  const show = searchVisible && state.history.stack.length > 1;
  bar.classList.toggle("hidden", !show);
  const back = $("#nav-float-back");
  const fwd = $("#nav-float-forward");
  const bw = navTarget(-1);
  const fw = navTarget(1);
  back.disabled = !bw;
  fwd.disabled = !fw;
  back.title = bw ? "后退：" + bw : "没有更早的查询";
  fwd.title = fw ? "前进：" + fw : "没有更新的查询";
  back.setAttribute("aria-label", back.title);
  fwd.setAttribute("aria-label", fwd.title);
}
function navHistoryTo(hist, word) {
  state.history = hist;
  if (word === EXPLORE_LABEL) {
    state.trail = TouitsuTrail.focus(state.trail, EXPLORE_LABEL);
    renderBreadcrumb();
    showExploreFromHistory();
    return;
  }
  if (state.explore.open) closeExplore({ restoreFocus: false, keepHistory: true });
  $("#query").value = word;
  const hit = batchNavAt(state.history.index);
  const batch = batchOptions(hit);
  if (hit) state.trail = TouitsuTrail.focusId(state.trail, hit.batch.ids[hit.offset]);
  renderBreadcrumb();
  doSearch(word, {
    record: false, keepScroll: true,
    batch: batch || undefined,
    trailJump: !!batch,
  });
}
function navBack() {
  const r = TouitsuHistory.back(state.history);
  if (!r.word) return;
  navHistoryTo(r.hist, r.word);
}
function navForward() {
  const r = TouitsuHistory.forward(state.history);
  if (!r.word) return;
  navHistoryTo(r.hist, r.word);
}
$("#nav-float-back").onclick = navBack;
$("#nav-float-forward").onclick = navForward;

/* ---- suggest ---- */
let suggestTimer = null;
let autoSearchTimer = null;
let suggestSeq = 0;
state.suggestItems = [];
state.suggestActive = -1;
state.suggestQuery = "";
state.suggestItemsQuery = "";
state.suggestTotal = 0;

function suggestParams(q) {
  const params = new URLSearchParams({ q, limit: "20" });
  if (state.ui.selectedTags.length) {
    params.set("tags", state.ui.selectedTags.join(","));
    params.set("tag_mode", "any");
  }
  applyScopeQuery(params);
  return params;
}
function suggestVisible() {
  return !$("#suggest").classList.contains("hidden") && state.suggestItems.length > 0;
}
function hideSuggest() {
  $("#suggest").classList.add("hidden");
  $("#query").setAttribute("aria-expanded", "false");
  $("#query").removeAttribute("aria-activedescendant");
  state.suggestActive = -1;
  if (isInlineSuggest() && !state.suggestItems.length) showSuggestPanel(false);
}
function showSuggest() {
  if (isInlineSuggest()) {
    showSuggestPanel(true);
    setSuggestExpanded(state.ui.suggestExpanded, { persist: false });
    if (!state.ui.suggestExpanded) return;
  }
  $("#suggest").classList.remove("hidden");
  $("#query").setAttribute("aria-expanded", "true");
}
function selectSuggest(item) {
  if (!item) return;
  // A visible row may belong to a previous query while the debounce runs.
  if (state.suggestItemsQuery !== $("#query").value.trim()) return;
  state.suggestPaused = false;
  $("#query").value = item.key;
  hideSuggest();
  doSearch(item.key, { record: true, keepScroll: true });
}
function cancelAutoSearch() {
  clearTimeout(autoSearchTimer);
  autoSearchTimer = null;
}
function scheduleAutoSearch(q) {
  cancelAutoSearch();
  if (!state.ui.autoSearch || state.suggestPaused || q.length < 2 || state.isComposing) return;
  autoSearchTimer = setTimeout(() => {
    autoSearchTimer = null;
    if ($("#query").value.trim() !== q) return;
    doSearch(q, { record: false, auto: true, keepScroll: true });
  }, 400);
}
async function fetchSuggest(q) {
  const seq = ++suggestSeq;
  state.suggestQuery = q;
  if (state.suggestAbort) state.suggestAbort.abort();
  const controller = new AbortController();
  state.suggestAbort = controller;
  let data;
  try {
    const r = await fetch("/api/suggest?" + suggestParams(q), { signal: controller.signal });
    if (!r.ok) throw new Error(`HTTP ${r.status}`);
    data = await r.json();
  } catch (e) {
    if (e.name === "AbortError") return;
    if (isInlineSuggest()) {
      showSuggestPanel(true);
      $("#suggest-count").textContent = "候选加载失败";
    }
    return;
  }
  if (seq !== suggestSeq || q !== $("#query").value.trim()) return;
  const box = $("#suggest");
  box.innerHTML = "";
  state.suggestItems = data.items || [];
  state.suggestItemsQuery = q;
  box.classList.remove("stale");
  state.suggestTotal = data.total_enabled || 0;
  state.suggestActive = -1;
  if (!state.suggestItems.length) {
    $("#suggest-count").textContent = "0 个";
    $("#suggest-hint").classList.add("hidden");
    if (isInlineSuggest()) {
      showSuggestPanel(true);
      setSuggestExpanded(state.ui.suggestExpanded, { persist: false });
      $("#suggest").classList.add("hidden");
      setResultsMuted(false);
    } else {
      hideSuggest();
    }
    return;
  }
  const labels = { exact: "精确", reading: "读音", deinflect: "活用还原", prefix: "前方匹配" };
  const order = ["exact", "reading", "deinflect", "prefix"];
  let index = 0;
  order.forEach((kind) => {
    const rows = state.suggestItems.filter((i) => i.kind === kind);
    if (!rows.length) return;
    const h = document.createElement("div");
    h.className = "suggest-section";
    h.textContent = labels[kind];
    box.appendChild(h);
    rows.forEach((item) => {
      const row = document.createElement("div");
      row.className = "suggest-row";
      row.id = "suggest-" + index;
      row.setAttribute("role", "option");
      row.dataset.index = String(index);
      row.dataset.key = item.key;
      const main = document.createElement("span");
      main.className = "suggest-main";
      const key = document.createElement("span");
      key.className = "suggest-key";
      key.lang = "ja";
      key.textContent = item.key;
      main.appendChild(key);
      const meta = document.createElement("span");
      meta.className = "suggest-meta";
      meta.textContent = item.dict_count > 1 ? `${item.dict_count} 部命中` : item.dict_name;
      main.appendChild(meta);
      if (item.trace && item.trace.length) {
        const tr = document.createElement("span");
        tr.className = "suggest-trace";
        tr.textContent = item.trace[item.trace.length - 1];
        main.appendChild(tr);
      }
      row.appendChild(main);
      const cov = document.createElement("span");
      cov.className = "suggest-coverage";
      cov.innerHTML = '<span class="cov-bar"><span class="cov-fill"></span></span><span class="cov-text">—</span>';
      row.appendChild(cov);
      // Keep the input focused until click fires; blurring first used to hide
      // the floating panel before the click reached the row.
      row.addEventListener("mousedown", (e) => e.preventDefault());
      row.onclick = () => selectSuggest(item);
      // Hover highlights but must not scroll the candidate list: the list is
      // often being wheel-scrolled toward its bottom items.
      row.onmouseenter = () => setSuggestActive(index, { scrollList: false });
      box.appendChild(row);
      index++;
    });
  });
  $("#suggest-count").textContent = state.suggestItems.length + " 个";
  $("#suggest-hint").classList.remove("hidden");
  if (!isInlineSuggest()) {
    const hint = document.createElement("div");
    hint.className = "suggest-hint";
    hint.textContent = "↑↓ 选择 · Enter 查询 · Esc 关闭";
    box.appendChild(hint);
  }
  showSuggest();
  setResultsMuted(true);
  idleFetchFrequency(state.suggestItems.map((i) => i.key), seq);
}
function setSuggestActive(index, opts = {}) {
  const rows = [...document.querySelectorAll("#suggest .suggest-row")];
  if (!rows.length) return;
  if (!suggestVisible()) {
    if (isInlineSuggest()) {
      state.suggestPaused = true;
      cancelAutoSearch();
      setSuggestExpanded(true, { persist: false });
    } else {
      showSuggest();
    }
  }
  if (index < 0) index = rows.length - 1;
  if (index >= rows.length) index = 0;
  state.suggestActive = index;
  rows.forEach((row, i) => row.classList.toggle("sel", i === index));
  $("#query").setAttribute("aria-activedescendant", "suggest-" + index);
  if (opts.scrollList === false) return;
  // Scroll only the candidate list. scrollIntoView() also scrolled the page,
  // so moving the mouse over a sticky candidate panel while reading pulled
  // the document back to the active row.
  const box = $("#suggest");
  if (!box) return;
  const boxRect = box.getBoundingClientRect();
  const rowRect = rows[index].getBoundingClientRect();
  if (rowRect.top < boxRect.top) box.scrollTop += rowRect.top - boxRect.top;
  else if (rowRect.bottom > boxRect.bottom) {
    box.scrollTop += rowRect.bottom - boxRect.bottom;
  }
}
function updateSuggestInputState() {
  const q = $("#query").value.trim();
  clearTimeout(suggestTimer);
  if (state.suggestAbort) state.suggestAbort.abort();
  const suggestBox = $("#suggest");
  if (suggestBox) {
    // Old candidates may remain visible until the debounce returns; never
    // let a click or Enter act on items from a different query.
    suggestBox.classList.toggle("stale",
      !!state.suggestItems.length && state.suggestItemsQuery !== q);
  }
  if (!q) {
    cancelAutoSearch();
    state.suggestItems = [];
    state.suggestQuery = "";
    state.suggestItemsQuery = "";
    if (suggestBox) suggestBox.classList.remove("stale");
    hideSuggest();
    showSuggestPanel(false);
    setResultsMuted(false);
    renderEmptyState();
    return;
  }
  $("#empty-state").classList.add("hidden");
  state.suggestAutoCollapsed = false;
  if (isInlineSuggest()) {
    showSuggestPanel(true);
    if (state.ui.suggestExpanded) setSuggestExpanded(true, { persist: false });
  }
  setResultsMuted(true);
  suggestTimer = setTimeout(() => fetchSuggest(q), 250);
  scheduleAutoSearch(q);
}
$("#query").addEventListener("compositionstart", () => {
  state.isComposing = true;
  cancelAutoSearch();
});
$("#query").addEventListener("compositionend", () => {
  state.isComposing = false;
  updateSuggestInputState();
});
$("#query").addEventListener("input", () => {
  if (state.isComposing) return;
  if (state.recommendOpen && $("#query").value.trim()) {
    state.recommendOpen = false;
    renderRecommendShelf();
  }
  updateSuggestInputState();
});
$("#query").addEventListener("focus", () => {
  const q = $("#query").value.trim();
  if (q && (state.suggestQuery !== q || !state.suggestItems.length)) fetchSuggest(q);
  else if (q && state.suggestItems.length) showSuggest();
});
$("#query").addEventListener("blur", () => {
  // Leaving the field exits the candidate-first emphasis; the inline panel
  // itself may stay available for a deliberate click.
  setResultsMuted(false);
  if (!isInlineSuggest()) hideSuggest();
});
$("#query").addEventListener("keydown", (e) => {
  if (e.isComposing || state.isComposing) return;
  const q = $("#query").value.trim();
  const fresh = !!q && state.suggestItemsQuery === q;
  const open = suggestVisible();
  if (e.key === "ArrowDown") {
    if (!fresh || !state.suggestItems.length) return;
    e.preventDefault();
    setSuggestActive(state.suggestActive + 1);
    return;
  }
  if (e.key === "ArrowUp" && fresh && state.suggestItems.length) {
    e.preventDefault();
    setSuggestActive(state.suggestActive - 1);
    return;
  }
  if (e.key === "Escape") {
    hideSuggest();
    setResultsMuted(false);
    if (isInlineSuggest()) setSuggestExpanded(false, { persist: false });
    return;
  }
  if (e.key === "Enter") {
    if (e.ctrlKey || e.metaKey) {
      e.preventDefault();
      if (state.ui.matchMode === "content") {
        toast("正文模式不支持连续查词");
        return;
      }
      if (typeof TouitsuBatch === "undefined") {
        doSearch(q, { record: true, batchFallback: true });
        return;
      }
      const parsed = TouitsuBatch.parse(q);
      if (parsed.overLimit) {
        toast(`连续查词最多 ${TouitsuBatch.MAX_WORDS} 个词，请分批`);
        return;
      }
      if (parsed.words.length >= 2) {
        hideSuggest();
        setResultsMuted(false);
        cancelAutoSearch();
        if (!startBatch(parsed.words)) {
          doSearch(q, { record: true, batchFallback: false });
        }
        return;
      }
      if (parsed.singleQuoted && parsed.words.length === 1) {
        $("#query").value = parsed.words[0];
        doSearch(parsed.words[0], { record: true });
        return;
      }
      doSearch(q, { record: true, batchFallback: true });
      return;
    }
    // If the list is stale (new text, debounce pending), Enter must search
    // what the user typed — not the previous query's first candidate.
    if (open && fresh) {
      e.preventDefault();
      selectSuggest(state.suggestItems[state.suggestActive >= 0 ? state.suggestActive : 0]);
    } else {
      doSearch(q, { record: true, batchFallback: true });
    }
  }
});
document.addEventListener("click", (e) => {
  if (isInlineSuggest()) return;
  if (!e.target.closest(".searchbar")) hideSuggest();
});
$("#suggest-toggle").onclick = () => {
  const open = $("#suggest-panel").classList.contains("collapsed");
  setSuggestExpanded(open);
  if (open) {
    // Browsing candidates deliberately pauses automatic result updates.
    state.suggestPaused = true;
    cancelAutoSearch();
    setResultsMuted(true);
    if (state.suggestItems.length) showSuggest();
  } else {
    state.suggestPaused = false;
    setResultsMuted(false);
    scheduleAutoSearch($("#query").value.trim());
  }
};
$("#btn-search").onclick = () => doSearch($("#query").value.trim(), {
  record: true, batchFallback: true,
});
$("#btn-advanced").onclick = () => {
  if (state.ui.consoleCollapsed) setConsoleCollapsed(false);
  document.body.classList.remove("console-compact");
  const isOpen = !$("#advanced").classList.contains("hidden");
  setAdvanced(!isOpen);
};
$("#group-select").onchange = (e) => {
  setScopeFromSelect(e.target.value);
  updateFilterToggleBadge();
  saveUI();
  rerunIfQuery();
};
$("#tag-all").onclick = () => {
  if (state.ui.tagSelectMode === "single") return;
  state.ui.selectedTags = TouitsuTags.selectAll(allTagIds());
  saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery();
};
$("#tag-invert").onclick = () => {
  if (state.ui.tagSelectMode === "single") return;
  state.ui.selectedTags = TouitsuTags.invertSelection(allTagIds(), state.ui.selectedTags);
  saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery();
};
$("#tag-clear").onclick = () => {
  state.ui.selectedTags = TouitsuTags.clearSelection();
  saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery();
};
document.querySelectorAll("#tag-select-mode button").forEach((b) => {
  b.onclick = () => setTagSelectMode(b.dataset.mode);
});
document.querySelectorAll("#match-mode button").forEach((b) => {
  b.onclick = () => {
    state.ui.matchMode = b.dataset.mode;
    saveUI(); renderMatchMode(); rerunIfQuery();
  };
});
$("#match-reset").onclick = () => {
  state.ui.matchMode = "full";
  saveUI(); renderMatchMode(); rerunIfQuery();
};

/* ---- dictionary library: shelf groups + batch + hot-add ---- */
function renderManager() {
  const wrap = $("#shelves");
  wrap.innerHTML = "";
  const filtered = TouitsuLibrary.filterDicts(state.dicts, state.libFilter);
  const shelves = TouitsuLibrary.groupDictionaries(filtered, state.tagRegistry, true)
    .filter((shelf) => shelf.dicts.length > 0);
  if (!shelves.length) {
    const e = document.createElement("div");
    e.className = "shelf-empty";
    e.textContent = state.libFilter ? "没有匹配的词典" : "词典库还没有词典";
    wrap.appendChild(e);
    updateBatchBar();
    return;
  }
  shelves.forEach((shelf) => {
    const sec = document.createElement("div");
    sec.className = "shelf";
    const collapsed = !!state.shelfCollapsed[shelf.tag];
    const head = document.createElement("div");
    head.className = "shelf-head";
    head.style.setProperty("--band", shelf.color);
    head.innerHTML = "";
    const band = document.createElement("span");
    band.className = "shelf-band";
    const title = document.createElement("span");
    title.className = "shelf-title";
    title.textContent = shelf.label;
    const count = document.createElement("span");
    count.className = "shelf-count";
    count.textContent = shelf.dicts.length;
    const arrow = document.createElement("span");
    arrow.className = "arrow";
    arrow.textContent = collapsed ? "▶" : "▼";
    head.append(band, title, count, arrow);
    head.onclick = () => {
      state.shelfCollapsed[shelf.tag] = !collapsed;
      saveShelfState();
      renderManager();
    };
    sec.appendChild(head);
    const body = document.createElement("div");
    body.className = "shelf-body" + (collapsed ? " hidden" : "");
    shelf.dicts.forEach((d) => body.appendChild(makeDictCard(d)));
    sec.appendChild(body);
    wrap.appendChild(sec);
  });
  updateBatchBar();
}

async function rescanDictionaries() {
  let r;
  try {
    r = await fetch("/api/rescan", { method: "POST" });
  } catch {
    toast("重新扫描失败：网络错误");
    return;
  }
  if (!r.ok) {
    toast("重新扫描失败");
    return;
  }
  await loadDicts();
  renderManager();
  rerunIfQuery();
  toast("已重新扫描词典源");
}

function makeDictCard(d) {
  const card = document.createElement("div");
  card.className = "dict-card" + (d.enabled ? "" : " disabled")
    + (state.libSelection.has(d.id) ? " selected" : "");
  card.dataset.id = d.id;
  card.draggable = !state.libSelectMode;
  card.ondragstart = (e) => {
    if (state.libSelectMode) { e.preventDefault(); return; }
    e.dataTransfer.setData("text/plain", d.id);
    e.dataTransfer.effectAllowed = "move";
    card.classList.add("dragging");
  };
  card.ondragend = () => {
    card.classList.remove("dragging", "drag-over", "drag-before", "drag-after");
  };
  const dropSide = (e) => {
    const r = card.getBoundingClientRect();
    return e.clientX > r.left + r.width / 2 ? "after" : "before";
  };
  card.ondragover = (e) => {
    if (state.libSelectMode) return;
    e.preventDefault();
    card.classList.toggle("drag-after", dropSide(e) === "after");
    card.classList.toggle("drag-before", dropSide(e) === "before");
    card.classList.add("drag-over");
  };
  card.ondragleave = () => {
    card.classList.remove("drag-over", "drag-before", "drag-after");
  };
  card.ondrop = (e) => {
    if (state.libSelectMode) return;
    e.preventDefault();
    card.classList.remove("drag-over", "drag-before", "drag-after");
    const dragged = e.dataTransfer.getData("text/plain");
    if (dragged && dragged !== d.id) {
      reorderDrag(dragged, d.id, dropSide(e) === "after");
    }
  };
  const top = document.createElement("div");
  top.className = "card-top";
  const sel = document.createElement("input");
  sel.type = "checkbox";
  sel.className = "card-select";
  sel.checked = state.libSelection.has(d.id);
  sel.setAttribute("aria-label", "选择 " + d.name);
  sel.onclick = (e) => {
    e.stopPropagation();
    toggleLibSelection(d.id, sel.checked);
  };
  top.appendChild(sel);
  const nameWrap = document.createElement("div");
  nameWrap.className = "card-name";
  const nm = document.createElement("span");
  nm.className = "name";
  nm.textContent = d.name;
  nameWrap.appendChild(nm);
  const chips = document.createElement("span");
  chips.className = "card-chips";
  (d.tags || []).forEach((t) => {
    const c = document.createElement("span");
    c.className = "tag";
    const dd = applyChipColor(c, t);
    c.textContent = dd.label;
    chips.appendChild(c);
  });
  nameWrap.appendChild(chips);
  nameWrap.onclick = () => {
    if (state.libSelectMode) toggleLibSelection(d.id, !state.libSelection.has(d.id));
    else openDictPanel(d.id);
  };
  top.appendChild(nameWrap);
  const toggle = document.createElement("button");
  toggle.className = "switch" + (d.enabled ? " on" : "");
  toggle.setAttribute("aria-pressed", d.enabled ? "true" : "false");
  toggle.title = d.enabled ? "启用中（点击禁用）" : "已禁用（点击启用）";
  toggle.onclick = (e) => {
    e.stopPropagation();
    saveDict(d.id, { enabled: !d.enabled });
  };
  top.appendChild(toggle);
  card.appendChild(top);
  const path = document.createElement("div");
  path.className = "card-path";
  path.textContent = "分组：" + ((d.groups || []).join("、") || "未分组");
  path.title = d.dir;
  card.appendChild(path);
  if (!d.available) {
    const warn = document.createElement("div");
    warn.className = "card-path danger-link";
    warn.textContent = "源文件缺失（源词典不会被修改）";
    card.appendChild(warn);
    const actions = document.createElement("div");
    actions.className = "card-path";
    const rescan = document.createElement("button");
    rescan.className = "link-btn";
    rescan.textContent = "重新扫描词典源";
    rescan.onclick = (e) => {
      e.stopPropagation();
      rescanDictionaries();
    };
    const locate = document.createElement("button");
    locate.className = "link-btn";
    locate.textContent = "重新定位…";
    locate.onclick = (e) => {
      e.stopPropagation();
      openAddModal(d.dir || "");
    };
    actions.append(rescan, locate);
    card.appendChild(actions);
  }
  if (card.draggable) {
    const grip = document.createElement("span");
    grip.className = "hint";
    grip.textContent = "拖拽调整优先级";
    card.appendChild(grip);
  }
  return card;
}

function toggleLibSelection(id, on) {
  if (on) state.libSelection.add(id);
  else state.libSelection.delete(id);
  updateBatchBar();
  const card = document.querySelector(`.dict-card[data-id="${id}"]`);
  if (card) {
    card.classList.toggle("selected", on);
    const box = card.querySelector(".card-select");
    if (box) box.checked = on;
  }
}

function setSelectMode(on) {
  state.libSelectMode = !!on;
  if (!on) state.libSelection.clear();
  document.body.classList.toggle("selecting", !!on);
  $("#btn-select-mode").setAttribute("aria-pressed", on ? "true" : "false");
  $("#btn-select-mode").textContent = on ? "退出多选" : "多选";
  $("#batch-actions").classList.toggle("hidden", !on);
  renderManager();
}

function openDeleteModal(ids) {
  state.deleteIds = [...ids];
  const box = $("#delete-names");
  box.innerHTML = "";
  state.deleteIds.forEach((id) => {
    const d = dictById(id);
    const row = document.createElement("div");
    row.textContent = d ? d.name : id;
    box.appendChild(row);
  });
  $("#delete-error").classList.add("hidden");
  $("#delete-cleanup").checked = false;
  $("#delete-modal").classList.remove("hidden");
}
function closeDeleteModal() {
  $("#delete-modal").classList.add("hidden");
  state.deleteIds = [];
}
async function confirmDelete() {
  const ids = state.deleteIds || [];
  if (!ids.length) return;
  let r;
  try {
    r = await fetch("/api/dictionaries/delete", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        ids,
        cleanup_indexes: $("#delete-cleanup").checked,
      }),
    });
  } catch {
    return;
  }
  if (!r.ok) {
    const err = await r.json().catch(() => ({}));
    $("#delete-error").textContent = err.detail || "移除失败";
    $("#delete-error").classList.remove("hidden");
    return;
  }
  closeDeleteModal();
  closeDictPanel();
  state.libSelection.clear();
  await loadDicts();
  renderManager();
  rerunIfQuery();
  toast("已从词典库移除（源文件未删除）");
}

/* ---- dictionary detail panel ---- */
function openDictPanel(id) {
  const d = dictById(id);
  if (!d) return;
  state.dictPanelId = id;
  state.dictDraftTags = new Set(d.tags || []);
  state.dictDraftGroups = TouitsuLibrary.formatGroups(d.groups);
  renderDictPanel();
  $("#dict-panel").classList.remove("hidden");
  $("#dict-panel-close").focus();
}
function closeDictPanel() {
  $("#dict-panel").classList.add("hidden");
  state.dictPanelId = null;
  state.dictDraftTags = new Set();
  state.dictDraftGroups = "";
}
function renderDictPanel() {
  const d = dictById(state.dictPanelId);
  const body = $("#dict-panel-body");
  if (!d) { closeDictPanel(); return; }
  $("#dict-panel-title").textContent = d.name;
  body.innerHTML = "";
  const selectedTags = state.dictDraftTags;
  const selectedGroups = state.dictDraftGroups;

  const tagRow = document.createElement("div");
  tagRow.className = "detail-row";
  const tagLabel = document.createElement("div");
  tagLabel.className = "detail-label";
  tagLabel.textContent = "标签";
  const tagHelp = document.createElement("div");
  tagHelp.className = "detail-help";
  tagHelp.textContent = "标签决定词典库层板与查词筛选；点击切换，可新建自定义标签。";
  const chips = document.createElement("div");
  chips.className = "detail-chips";
  allTagIds().forEach((tag) => {
    const btn = document.createElement("button");
    btn.className = "chip" + (selectedTags.has(tag) ? " on" : "");
    btn.setAttribute("aria-pressed", selectedTags.has(tag) ? "true" : "false");
    const dd = applyChipColor(btn, tag);
    btn.textContent = dd.label;
    btn.onclick = () => {
      if (selectedTags.has(tag)) selectedTags.delete(tag);
      else selectedTags.add(tag);
      const on = selectedTags.has(tag);
      btn.classList.toggle("on", on);
      btn.setAttribute("aria-pressed", on ? "true" : "false");
    };
    chips.appendChild(btn);
  });
  const newTag = document.createElement("input");
  newTag.className = "detail-input";
  newTag.placeholder = "新建标签名，如：惯用语";
  const addTag = document.createElement("button");
  addTag.className = "link-btn";
  addTag.textContent = "添加标签";
  addTag.onclick = async () => {
    const label = newTag.value.trim();
    if (!label) return;
    const r = await fetch("/api/tags", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ label }),
    });
    if (!r.ok) { toast((await r.json().catch(() => ({}))).detail || "新建标签失败"); return; }
    const created = await r.json();
    state.tagRegistry = await (await fetch("/api/tags")).json();
    state.dictDraftTags.add(created.id);
    renderDictPanel();
    toast("已新建标签");
  };
  tagRow.append(tagLabel, tagHelp, chips, newTag, addTag);

  const groupRow = document.createElement("div");
  groupRow.className = "detail-row";
  const gl = document.createElement("div");
  gl.className = "detail-label";
  gl.textContent = "分组名";
  const gh = document.createElement("div");
  gh.className = "detail-help";
  gh.textContent = "默认取词典所在最后一级文件夹名；用于查词页的「分组」筛选，不影响词典库层板。多个分组用逗号或「、」分隔。";
  const gInput = document.createElement("input");
  gInput.className = "detail-input";
  gInput.value = selectedGroups;
  gInput.placeholder = "例如：" + (d.dir ? d.dir.split(/[\\/]/).pop() : "");
  gInput.oninput = () => { state.dictDraftGroups = gInput.value; };
  groupRow.append(gl, gh, gInput);

  const info = document.createElement("div");
  info.className = "detail-row";
  const infoLabel = document.createElement("div");
  infoLabel.className = "detail-label";
  infoLabel.textContent = "来源与状态";
  const infoText = document.createElement("div");
  infoText.className = "detail-help";
  infoText.textContent = `${d.mdx_path} · 分组：${selectedGroups || "未分组"} · 词条：${d.available ? "源文件可用" : "源文件缺失"}`;
  info.append(infoLabel, infoText);

  const scriptRow = document.createElement("div");
  scriptRow.className = "detail-row";
  const sl = document.createElement("div");
  sl.className = "detail-label";
  sl.textContent = "词典脚本（覆盖全局）";
  const sh = document.createElement("div");
  sh.className = "detail-help";
  sh.textContent = "默认跟随设置中的严格/兼容模式；允许脚本会降低安全性，需确认。";
  const scriptSel = document.createElement("select");
  scriptSel.className = "detail-input";
  [["inherit", "跟随全局"], ["deny", "禁止（严格）"], ["allow", "允许（兼容）"]].forEach(([v, label]) => {
    const o = document.createElement("option");
    o.value = v;
    o.textContent = label;
    if ((d.allow_scripts == null && v === "inherit")
      || (d.allow_scripts === true && v === "allow")
      || (d.allow_scripts === false && v === "deny")) o.selected = true;
    scriptSel.appendChild(o);
  });
  scriptSel.onchange = () => {
    if (scriptSel.value === "allow" && !window.confirm("仅对可信词典启用脚本；继续？")) {
      scriptSel.value = d.allow_scripts === true ? "allow" : "inherit";
      return;
    }
    saveDict(d.id, { script_mode: scriptSel.value });
  };
  scriptRow.append(sl, sh, scriptSel);

  const actions = document.createElement("div");
  actions.className = "detail-actions";
  const save = document.createElement("button");
  save.className = "primary-btn";
  save.textContent = "保存";
  save.onclick = () => withBusyButton(save, () => {
    const tags = [...state.dictDraftTags];
    const groups = TouitsuLibrary.parseGroups(gInput.value);
    return saveDict(d.id, { tags, groups });
  }, "保存中…");
  // Chips need a data-tag so debugging/tests don't depend on display labels.
  [...chips.children].forEach((el, i) => { el.dataset.tag = allTagIds()[i]; });
  const neighbors = TouitsuLibrary.shelfNeighbors(state.dicts, state.tagRegistry, d.id);
  const left = document.createElement("button");
  left.className = "link-btn";
  left.textContent = "左移";
  left.disabled = !neighbors.left;
  left.title = neighbors.left
    ? "在同一分类层板内左移（与「" + neighbors.left.name + "」交换）"
    : "已在层板最左端";
  left.onclick = () => {
    left.disabled = true; right.disabled = true;
    moveShelfPriority(d.id, -1);
  };
  const right = document.createElement("button");
  right.className = "link-btn";
  right.textContent = "右移";
  right.disabled = !neighbors.right;
  right.title = neighbors.right
    ? "在同一分类层板内右移（与「" + neighbors.right.name + "」交换）"
    : "已在层板最右端";
  right.onclick = () => {
    left.disabled = true; right.disabled = true;
    moveShelfPriority(d.id, 1);
  };
  const del = document.createElement("button");
  del.className = "link-btn danger-link";
  del.textContent = "移除词典";
  del.onclick = () => openDeleteModal([d.id]);
  actions.append(save, left, right, del);

  body.append(tagRow, groupRow, scriptRow, info, actions);
}
$("#dict-panel-close").onclick = closeDictPanel;
$("#delete-close").onclick = closeDeleteModal;
$("#delete-cancel").onclick = closeDeleteModal;
$("#delete-confirm").onclick = () => withBusyButton($("#delete-confirm"), confirmDelete, "移除中…");
$("#btn-select-mode").onclick = () => setSelectMode(!state.libSelectMode);
$("#batch-all").onclick = () => {
  state.dicts.forEach((d) => state.libSelection.add(d.id));
  renderManager();
};
$("#batch-cancel").onclick = () => setSelectMode(false);
$("#batch-delete").onclick = () => openDeleteModal([...state.libSelection]);

function samePrimaryShelf(a, b) {
  return TouitsuLibrary.primaryTag(a, state.tagRegistry)
    === TouitsuLibrary.primaryTag(b, state.tagRegistry);
}
async function reorderDrag(dragged, target, after = false) {
  const a = dictById(dragged);
  const b = dictById(target);
  if (!a || !b) return;
  if (!samePrimaryShelf(a, b)) {
    toast("跨层板拖拽不会改变分类；请通过标签修改分类");
    return;
  }
  const ordered = [...state.dicts]
    .sort((x, y) => (x.priority || 0) - (y.priority || 0))
    .map((d) => d.id);
  const next = after
    ? TouitsuLibrary.moveAfter(ordered, dragged, target)
    : TouitsuLibrary.moveBefore(ordered, dragged, target);
  if (next.join("\u0001") === ordered.join("\u0001")) return;
  const r = await fetch("/api/priority", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ordered_ids: next }),
  }).catch(() => null);
  if (!r || !r.ok) { toast("调整优先级失败"); return; }
  await loadDicts();
  renderManager();
  rerunIfQuery();
  toast("已调整层板内顺序");
}

async function moveShelfPriority(id, delta) {
  const neighbors = TouitsuLibrary.shelfNeighbors(state.dicts, state.tagRegistry, id);
  const other = delta < 0 ? neighbors.left : neighbors.right;
  if (!other) return;
  const ordered = [...state.dicts].sort((a, b) => (a.priority || 0) - (b.priority || 0));
  const i = ordered.findIndex((d) => d.id === id);
  const j = ordered.findIndex((d) => d.id === other.id);
  if (i < 0 || j < 0) return;
  [ordered[i], ordered[j]] = [ordered[j], ordered[i]];
  const r = await fetch("/api/priority", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ordered_ids: ordered.map((d) => d.id) }),
  }).catch(() => null);
  if (!r || !r.ok) { toast("调整层板顺序失败"); return; }
  await loadDicts();
  renderManager();
  rerunIfQuery();
  if (state.dictPanelId === id) renderDictPanel();
  toast("已调整层板内顺序");
}

function updateBatchBar() {
  const n = state.libSelection.size;
  $("#batch-enable").disabled = n === 0;
  $("#batch-disable").disabled = n === 0;
  $("#batch-delete").disabled = n === 0;
  $("#batch-count").textContent = n ? `已选 ${n} 部` : "";
}
async function batchSet(enabled) {
  const ids = [...state.libSelection];
  const r = await fetch("/api/dictionaries/batch", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ids, enabled }),
  });
  if (!r.ok) { toast("批量操作失败"); return; }
  // Keep the selection so a disable can be followed immediately by
  // "启用所选" without re-selecting every card. Drop ids that vanished.
  await loadDicts();
  const alive = new Set(state.dicts.map((d) => d.id));
  for (const id of [...state.libSelection]) {
    if (!alive.has(id)) state.libSelection.delete(id);
  }
  renderManager();
  rerunIfQuery();
  toast(enabled ? "已启用所选" : "已禁用所选");
}

async function saveDict(id, body) {
  let r;
  try {
    r = await fetch("/api/dictionaries/" + id, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify(body),
    });
  } catch {
    return;
  }
  if (!r.ok) {
    const err = await r.json().catch(() => ({}));
    toast(err.detail || "保存失败");
    return;
  }
  toast("已保存");
  closeDictPanel();
  await loadDicts();
  renderManager();
  rerunIfQuery();
}

/* ---- server-side folder browser ---- */
state.folderPickCallback = null;
state.folderPath = "";

async function openFolderPicker(callback, initial) {
  state.folderPickCallback = callback;
  $("#folder-modal").classList.remove("hidden");
  $("#folder-error").classList.add("hidden");
  const roots = await (await fetch("/api/fs/roots")).json();
  const box = $("#folder-roots");
  box.innerHTML = "";
  roots.forEach((r) => {
    const b = document.createElement("button");
    b.className = "chip";
    b.textContent = r.name;
    b.onclick = () => loadFolder(r.path);
    box.appendChild(b);
  });
  let last = "";
  try { last = localStorage.getItem("touitsu.lastFolder") || ""; } catch {}
  loadFolder(initial || last || roots[0]?.path || "");
}
async function loadFolder(path) {
  try {
    const r = await fetch("/api/fs/list?path=" + encodeURIComponent(path));
    if (!r.ok) {
      const e = await r.json().catch(() => ({}));
      $("#folder-error").textContent = e.detail || "无法读取目录";
      $("#folder-error").classList.remove("hidden");
      return;
    }
    const data = await r.json();
    state.folderPath = data.path;
    try { localStorage.setItem("touitsu.lastFolder", data.path); } catch {}
    $("#folder-path").textContent = data.path;
    const list = $("#folder-list");
    list.innerHTML = "";
    if (data.parent) {
      const up = document.createElement("button");
      up.className = "folder-row";
      up.textContent = "↑ 上一级";
      up.onclick = () => loadFolder(data.parent);
      list.appendChild(up);
    }
    data.dirs.forEach((d) => {
      const row = document.createElement("button");
      row.className = "folder-row";
      row.textContent = "📁 " + d.name;
      row.onclick = () => loadFolder(d.path);
      list.appendChild(row);
    });
    if (!data.dirs.length && !data.parent) {
      const empty = document.createElement("div");
      empty.className = "hint";
      empty.textContent = "没有可进入的子文件夹";
      list.appendChild(empty);
    }
  } catch {
    $("#folder-error").textContent = "目录读取失败";
    $("#folder-error").classList.remove("hidden");
  }
}
function closeFolderPicker() {
  $("#folder-modal").classList.add("hidden");
  state.folderPickCallback = null;
}
$("#folder-close").onclick = closeFolderPicker;
$("#folder-cancel").onclick = closeFolderPicker;
$("#folder-choose").onclick = () => {
  const cb = state.folderPickCallback;
  const path = state.folderPath;
  closeFolderPicker();
  if (cb && path) cb(path);
};

/* ---- settings drawer ---- */
state.setupStatus = null;
state.removedDicts = [];

function setNested(obj, dotted, value) {
  const parts = dotted.split(".");
  let node = obj;
  parts.slice(0, -1).forEach((p) => {
    if (!node[p] || typeof node[p] !== "object") node[p] = {};
    node = node[p];
  });
  node[parts[parts.length - 1]] = value;
}
async function postSetting(key, value) {
  let r;
  try {
    r = await fetch("/api/config/setting", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ key, value }),
    });
  } catch {
    toast(state.readOnly ? "只读模式：请先配对设备" : "设置保存失败");
    return false;
  }
  if (!r.ok) {
    toast((await r.json().catch(() => ({}))).detail || "设置保存失败");
    return false;
  }
  state.config = await r.json();
  setNested(state.config, key, value);
  return true;
}
async function openSettings(sectionId) {
  closeDictPanel();
  closeEntryPanel();
  $("#settings-panel").classList.remove("hidden");
  await refreshSetupStatus();
  renderSettings();
  if (typeof sectionId === "string" && sectionId) {
    const target = document.getElementById(sectionId);
    if (target) target.scrollIntoView({ behavior: "smooth", block: "start" });
  }
}
function closeSettings() {
  $("#settings-panel").classList.add("hidden");
}
async function refreshSetupStatus() {
  try { state.setupStatus = await (await fetch("/api/setup/status")).json(); } catch {}
  try { state.removedDicts = await (await fetch("/api/dictionaries/removed")).json(); } catch {}
  try { state.contentStatus = await (await fetch("/api/content/status")).json(); } catch { state.contentStatus = []; }
  try { state.corpusStatus = await (await fetch("/api/corpus/status")).json(); } catch {}
}
function settingsSection(title, nodes, id) {
  const sec = document.createElement("section");
  sec.className = "settings-section";
  if (id) sec.id = id;
  const h = document.createElement("h3");
  h.textContent = title;
  sec.appendChild(h);
  nodes.forEach((n) => sec.appendChild(n));
  return sec;
}
function settingsLine(label, control) {
  const row = document.createElement("div");
  row.className = "settings-line";
  const l = document.createElement("span");
  l.textContent = label;
  row.append(l, control);
  return row;
}
function settingsButton(label, cls, fn) {
  const b = document.createElement("button");
  b.className = cls || "link-btn";
  b.textContent = label;
  b.onclick = fn;
  return b;
}
function settingsSelect(options, value, onChange) {
  const sel = document.createElement("select");
  options.forEach(([v, label]) => {
    const o = document.createElement("option");
    o.value = String(v);
    o.textContent = label;
    if (String(v) === String(value)) o.selected = true;
    sel.appendChild(o);
  });
  sel.onchange = () => onChange(sel.value);
  return sel;
}
function settingsCheckbox(checked, label, onChange) {
  const lab = document.createElement("label");
  lab.className = "deinflect-toggle";
  const cb = document.createElement("input");
  cb.type = "checkbox";
  cb.checked = !!checked;
  cb.onchange = () => onChange(cb.checked);
  lab.append(cb, document.createTextNode(" " + label));
  return lab;
}
function settingHint(text) {
  const d = document.createElement("div");
  d.className = "detail-help";
  d.textContent = text;
  return d;
}
function trackSettingsJob(jobId, label, queued) {
  if (queued) toast(`${label}已排队，当前任务结束后自动开始`, {
    label: "查看进度", fn: () => openSettings("settings-sec-data"),
  });
  const setJobText = (txt) => {
    state.lastSettingsJobText = txt;
    const el = $("#settings-job");
    if (el) el.textContent = txt;
    updateJobIndicator();
  };
  setJobText(`${label}：准备中…`);
  pollJob(jobId, (job) => {
    const stateText = job.state === "queued"
      ? `排队中${job.queue_position ? `（第 ${job.queue_position} 位）` : ""}`
      : `${job.phase || "处理中"} ${Math.round(job.percent || 0)}%`;
    setJobText(`${label}：${stateText}` +
      (job.state !== "queued" && job.total ? `（${job.done}/${job.total}）` : ""));
  }, () => {
    setJobText(`${label}：完成`);
    toast(`${label}完成`);
    refreshSetupStatus().then(() => {
      if (isShown("#settings-panel")) renderSettings();
    });
  }, (job) => {
    setJobText(`${label}：${job.error || "失败"}`);
    toast(job.error || `${label}失败`);
  });
}

async function runSettingsJob(path, body, label) {
  let r;
  try {
    r = await fetch(path, {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: body == null ? undefined : JSON.stringify(body),
    });
  } catch {
    toast(state.readOnly ? "只读模式：请先配对设备" : "任务启动失败");
    return;
  }
  if (!r.ok) {
    toast((await r.json().catch(() => ({}))).detail || "任务启动失败");
    return;
  }
  const { job_id, queued } = await r.json();
  trackSettingsJob(job_id, label, queued);
}
function renderSettings() {
  const body = $("#settings-body");
  if (!body) return;
  body.innerHTML = "";
  const cfg = state.config || {};
  const sec = cfg.security || {};
  const search = cfg.search || {};
  const st = state.setupStatus || {};

  const anchorNav = document.createElement("nav");
  anchorNav.className = "settings-anchors";
  anchorNav.setAttribute("aria-label", "设置分区快速跳转");
  [
    ["settings-sec-appearance", "外观"],
    ["settings-sec-search", "搜索"],
    ["settings-sec-net", "网络/安全"],
    ["settings-sec-unidic", "UniDic"],
    ["settings-sec-data", "数据维护"],
  ].forEach(([secId, label]) => {
    anchorNav.appendChild(settingsButton(label, "link-btn", () => {
      const target = document.getElementById(secId);
      if (target) target.scrollIntoView({ behavior: "smooth", block: "start" });
    }));
  });
  body.appendChild(anchorNav);

  body.appendChild(settingsSection("外观", [
    settingsLine("主题", settingsSelect(
      [["system", "跟随系统"], ["light", "浅色"], ["dark", "深色"]],
      state.ui.themeMode || "system",
      (v) => { state.ui.themeMode = v; saveUI(); applyTheme(); renderSettings(); }
    )),
  ], "settings-sec-appearance"));

  const modeSel = settingsSelect(
    [["localhost", "仅本机"], ["lan", "局域网"], ["off", "关闭（仅本机，无发现）"]],
    (cfg.network && cfg.network.mode) || "localhost",
    async (v) => {
      if (await postSetting("network.mode", v)) {
        toast("网络模式已保存；重启服务后生效");
        renderSettings();
      }
    }
  );
  const netNodes = [
    settingsLine("网络模式", modeSel),
    settingHint("网络模式和绑定地址修改后需重启服务；重启后需重新配对。"),
    settingHint(`LAN 地址：${(state.network && state.network.lan_address) || "未启用"} · mDNS：${(state.network && state.network.mdns_name) || "touitsu"}（需系统/路由支持，应用不广播）`),
  ];
  const paired = !!(state.network && state.network.paired);
  netNodes.push(settingsLine("配对状态", (() => {
    const span = document.createElement("span");
    span.textContent = paired ? "已配对（短期会话）" : (state.remote ? "未配对（只读）" : "本机模式（无需配对）");
    return span;
  })()));
  const netActions = document.createElement("div");
  netActions.className = "detail-actions";
  if (paired) {
    netActions.appendChild(settingsButton("退出配对", "link-btn", async () => {
      await fetch("/api/pair/logout", { method: "POST" }).catch(() => {});
      state.network.paired = false;
      state.readOnly = state.remote && state.network.pairing_required;
      document.body.classList.toggle("readonly", state.readOnly);
      renderPairBanner();
      renderSettings();
    }));
  }
  netActions.appendChild(settingsButton("查看/复制主 token", "link-btn", async () => {
    const r = await fetch("/api/pair/token");
    if (!r.ok) { toast("主 token 仅限本机查看"); return; }
    const data = await r.json();
    writeClipboard(data.token || "", "已复制 token");
  }));
  netActions.appendChild(settingsButton("轮换 token", "link-btn danger-link", async () => {
    if (!window.confirm("轮换后所有已配对设备需重新配对，继续？")) return;
    const r = await fetch("/api/pair/rotate", { method: "POST" });
    if (!r.ok) { toast("轮换失败（仅本机/主 token 可操作）"); return; }
    const data = await r.json();
    state.network.paired = false;
    toast("token 已轮换；新 token 已复制");
    writeClipboard(data.token || "", "已复制 token");
    renderSettings();
  }));
  netNodes.push(netActions);
  netNodes.push(settingsCheckbox(sec.allow_external_resources, "允许词条加载外部资源（仅 https）", async (v) => {
    if (await postSetting("security.allow_external_resources", v)) {
      toast(v ? "外部资源已放行" : "外部资源已限制");
      rerunIfQuery();
      renderSettings();
    }
  }));
  const scriptSel = settingsSelect(
    [[false, "严格（默认禁脚本）"], [true, "兼容（允许词典脚本联网）"]],
    !!sec.allow_dictionary_scripts,
    async (v) => {
      const allow = v === "true";
      if (allow && !window.confirm("兼容模式会允许词典自带脚本访问网络并降低安全性，确定？")) {
        renderSettings();
        return;
      }
      if (await postSetting("security.allow_dictionary_scripts", allow)) {
        toast(allow ? "已切换到兼容模式" : "已切换到严格模式");
        rerunIfQuery();
        renderSettings();
      }
    }
  );
  // Select values are strings; normalize the boolean options.
  [...scriptSel.options].forEach((o) => { o.value = o.textContent.startsWith("兼容") ? "true" : "false"; });
  netNodes.push(settingsLine("词典脚本", scriptSel));
  const searchNodes = [
    settingsLine("默认匹配模式", settingsSelect(
      [["full", "智能"], ["prefix", "前方"], ["suffix", "后方"], ["content", "正文（需建索引）"]],
      state.ui.matchMode,
      (v) => { state.ui.matchMode = v; saveUI(); renderMatchMode(); rerunIfQuery(); }
    )),
    settingsCheckbox(state.ui.useDeinflect, "活用还原", (v) => {
      state.ui.useDeinflect = v;
      $("#use-deinflect").checked = v;
      saveUI();
      rerunIfQuery();
    }),
    settingsCheckbox(state.ui.autoSearch, "自动开始查询（输入停顿后，≥2 字）", (v) => {
      state.ui.autoSearch = v;
      saveUI();
      if (!v) cancelAutoSearch();
      else scheduleAutoSearch($("#query").value.trim());
    }),
    settingsCheckbox(state.ui.inlineSuggest, "行内候选面板（替代浮层）", (v) => {
      state.ui.inlineSuggest = v;
      state.suggestPaused = false;
      saveUI();
      applySuggestMode();
      updateSuggestInputState();
    }),
    settingsCheckbox(state.ui.selectionReading, "选中文字显示日语读音（UniDic 假名 + 音调；默认开启）", (v) => {
      state.ui.selectionReading = v;
      saveUI();
      if (v) {
        const w = $("#sel-bubble").dataset.word;
        if (w && !selPopRoot().classList.contains("hidden")) loadSelReading(w);
      } else {
        dropSelReading();
      }
    }),
    settingHint("开启后，划词气泡上方显示读音与音调（如 たすけて[2]）；展开词带可在「原形 / 变形」之间切换，默认变形。变形模式覆盖常用动词活用与助动词链；标点作为不可点击连接词显示。缺少 UniDic/fugashi 时只隐藏读音胶囊，选中查词始终可用。"),
    settingsCheckbox(!!(search.unidic_lemma), "UniDic 词形还原（可选 reranker）", async (v) => {
      if (await postSetting("search.unidic_lemma", v)) toast(v ? "已启用 UniDic 词形还原" : "已关闭");
    }),
    settingsLine("并置排列", settingsSelect(
      [["row", "行优先（推荐）"], ["column", "列优先（A/B）"]],
      search.masonry_mode || "row",
      async (v) => {
        if (await postSetting("search.masonry_mode", v)) {
          state.ui.masonryMode = v;
          saveUI();
          rerunIfQuery();
          renderSettings();
        }
      }
    )),
  ];
  searchNodes.push(settingsCheckbox(!!(cfg.ranking && cfg.ranking.frequency.enabled), "收录度/语料词频参考（异步）", async (v) => {
    if (await postSetting("ranking.frequency.enabled", v)) {
      toast(v ? "频率参考已开启" : "频率参考已关闭");
      renderFreqToggle();
      renderSettings();
    }
  }));
  searchNodes.push(settingsCheckbox(
    !!(cfg.ranking && cfg.ranking.frequency.corpus_sort),
    "按导入的语料词频排序（候选/结果；无语料时回退原顺序）",
    async (v) => {
      if (await postSetting("ranking.frequency.corpus_sort", v)) {
        toast(v ? "已按语料词频排序" : "已恢复词典顺序");
        rerunIfQuery();
        renderSettings();
      }
    }
  ));
  body.appendChild(settingsSection("搜索", searchNodes, "settings-sec-search"));
  body.appendChild(settingsSection("网络与连接", netNodes, "settings-sec-net"));

  body.appendChild(settingsSection("Anki 导出", [
    settingsCheckbox(state.ui.ankiAudio, "导出时包含音频（生成 ZIP，含 media/ 文件夹）", (v) => {
      state.ui.ankiAudio = v;
      saveUI();
    }),
    settingHint("卡片按钮「Anki」导出当前卡片的词条；无音频时下载 CSV，有音频时下载 ZIP。"),
  ]));

  const rootNodes = [];
  (cfg.source_roots || []).forEach((root) => {
    const row = document.createElement("div");
    row.className = "settings-line";
    const name = document.createElement("span");
    name.textContent = root;
    row.appendChild(name);
    row.appendChild(settingsButton("移除", "link-btn danger-link", async () => {
      const roots = (cfg.source_roots || []).filter((x) => x !== root);
      const r = await fetch("/api/config", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ source_roots: roots }),
      });
      if (!r.ok) { toast("移除失败"); return; }
      state.config = await r.json();
      await loadDicts();
      renderManager();
      renderSettings();
    }));
    rootNodes.push(row);
  });
  rootNodes.push(settingsButton("添加词典源文件夹…", "link-btn", () => {
    openFolderPicker(async (path) => {
      if (!window.confirm(
        "词典源会扫描整个文件夹：其中所有 .mdx 都会被注册并自动启用。继续？"
      )) return;
      const roots = [...new Set([...(cfg.source_roots || []), path])];
      const r = await fetch("/api/config", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ source_roots: roots }),
      });
      if (!r.ok) { toast("添加失败"); return; }
      const next = await r.json();
      state.config = next;
      const added = (next.scanned && next.scanned.added) || 0;
      await loadDicts();
      renderManager();
      renderSettings();
      toast(added ? `已添加词典源，发现 ${added} 部新词典` : "已添加词典源（没有新词典）");
    });
  }));
  body.appendChild(settingsSection("词典源", rootNodes));

  const unidic = st.unidic || {};
  const deps = st.dependencies || {};
  const backendLabel = unidic.backend || "未检测到";
  const uniStatus = !unidic.valid
    ? "未配置或路径无效（可选）"
    : (unidic.backend
      ? `可用 · 实际后端：${backendLabel}`
      : "路径有效，但没有可用的分词后端");
  const uniNodes = [
    settingHint(`状态：${uniStatus} · 实际路径：${unidic.path || "未配置"}`),
    settingHint(`后端：${backendLabel} · 版本：${unidic.backend_version || "—"} · fugashi：${deps.fugashi ? "已安装" : "未安装"} · MeCab：${deps.mecab ? "已安装" : "未安装"}`),
    ...(unidic.fallback_used
      ? [settingHint(`已选择 ${unidic.configured_backend}，但该后端不可用；读音/音调已回退到 ${unidic.backend}。`)]
      : []),
    settingHint("fugashi 本身就是 MeCab 的 Python 绑定；查询热路径不会启动 mecab 命令行。缺失时基础查词仍可用，读音/音调降级。"),
    settingsLine("分词后端", settingsSelect(
      [["auto", "自动（优先 fugashi）"], ["fugashi", "fugashi（推荐）"], ["mecab", "MeCab 绑定（可选）"]],
      unidic.configured_backend || "auto",
      async (v) => {
        if (await postSetting("unidic.backend", v)) {
          toast("UniDic 后端已保存");
          await refreshSetupStatus();
          renderSettings();
        }
      }
    )),
  ];
  if (!deps.fugashi && !deps.mecab) {
    uniNodes.push(settingHint("可选安装：在 .venv 中执行 pip install fugashi，然后回来重新检测。"));
  }
  const uniActions = document.createElement("div");
  uniActions.className = "detail-actions";
  uniActions.appendChild(settingsButton("选择 UniDic 文件夹…", "link-btn", () => {
    openFolderPicker(async (path) => {
      const r = await fetch("/api/setup/unidic", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ path }),
      });
      if (!r.ok) { toast((await r.json().catch(() => ({}))).detail || "UniDic 路径无效"); return; }
      toast("UniDic 路径已保存");
      await refreshSetupStatus();
      renderSettings();
    });
  }));
  uniActions.appendChild(settingsButton("重新检测", "link-btn", async () => {
    await refreshSetupStatus();
    renderSettings();
    toast("已重新检测 UniDic 与依赖");
  }));
  uniActions.appendChild(settingsButton("构建全部读音", "link-btn", () => {
    runSettingsJob("/api/jobs/readings", {}, "读音构建");
  }));
  const link = document.createElement("a");
  link.href = "https://clrd.ninjal.ac.jp/unidic/";
  link.target = "_blank";
  link.rel = "noopener noreferrer";
  link.textContent = "官方 UniDic 下载";
  link.className = "link-btn";
  uniActions.appendChild(link);
  uniNodes.push(uniActions);
  body.appendChild(settingsSection("UniDic（读音/音调可选）", uniNodes, "settings-sec-unidic"));

  const indexes = st.indexes || [];
  const reverseReady = indexes.filter((x) => x.reverse_ready).length;
  const contentIndexes = state.contentStatus || [];
  const contentReady = contentIndexes.filter((x) => x.current).length;
  const corpus = state.corpusStatus || (st.frequency && st.frequency.corpus) || {};
  const dataNodes = [
    settingHint(`词典 ${st.dictionaries ? st.dictionaries.total : 0} 部 · 已索引 ${st.dictionaries ? st.dictionaries.indexed : 0} · 读音 ${st.dictionaries ? st.dictionaries.readings : 0}`),
    settingHint(`后方查询索引：${reverseReady}/${indexes.length} 部已就绪；未就绪时自动回退并在后台升级。`),
    settingHint(`正文索引：${contentReady}/${contentIndexes.length} 部就绪；正文搜索只读已建索引，不阻塞普通查词。`),
    settingHint(`语料词频：${corpus.built ? `${corpus.words} 词（${corpus.source || "已导入"}）` : "未导入；当前使用词典收录度回退"}。`),
  ];
  const dataActions = document.createElement("div");
  dataActions.className = "detail-actions";
  dataActions.appendChild(settingsButton("建立全部索引", "link-btn", () => {
    runSettingsJob("/api/jobs/index", {}, "建立索引");
  }));
  dataActions.appendChild(settingsButton("建立正文索引", "link-btn", () => {
    runSettingsJob("/api/jobs/content", {}, "建立正文索引");
  }));
  dataActions.appendChild(settingsButton("重建收录度索引", "link-btn", () => {
    runSettingsJob("/api/jobs/frequency", null, "重建收录度");
  }));
  const corpusInput = document.createElement("input");
  corpusInput.type = "text";
  corpusInput.className = "detail-input";
  corpusInput.placeholder = "语料文件路径（TSV/CSV/JSONL）";
  const corpusImport = settingsButton("导入语料词频", "link-btn", () => {
    const path = corpusInput.value.trim();
    if (!path) { toast("请填写语料文件路径"); return; }
    runSettingsJob("/api/jobs/frequency/import", { path }, "导入语料词频");
  });
  const corpusRow = document.createElement("div");
  corpusRow.className = "settings-line";
  const corpusLabel = document.createElement("span");
  corpusLabel.textContent = "语料词频";
  corpusRow.append(corpusLabel, corpusInput, corpusImport);
  dataNodes.push(corpusRow);
  const jobState = document.createElement("div");
  jobState.id = "settings-job";
  jobState.className = "hint";
  jobState.textContent = state.lastSettingsJobText || "";
  dataNodes.push(jobState);
  dataActions.appendChild(settingsButton("存储迁移检查", "link-btn", async () => {
    const r = await fetch("/api/migrate", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "dry-run" }),
    });
    const data = await r.json();
    toast(data.needs_migration ? "检测到需要迁移（可执行迁移，自动备份）" : "存储格式已是最新");
  }));
  dataActions.appendChild(settingsButton("执行迁移（自动备份）", "link-btn", async () => {
    if (!window.confirm("将备份 data/ 并迁移 schema/groups/索引；失败保留旧数据。继续？")) return;
    const r = await fetch("/api/migrate", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "apply" }),
    });
    const data = await r.json().catch(() => ({}));
    toast(r.ok ? "迁移完成，备份：" + (data.backup_dir || "") : (data.detail || "迁移失败"));
    await refreshSetupStatus();
    await loadDicts();
    renderManager();
    renderSettings();
  }));
  dataActions.appendChild(settingsButton("回滚最近迁移", "link-btn danger-link", async () => {
    if (!window.confirm("恢复最近一次迁移备份，并删除本次新建的索引副本。继续？")) return;
    const r = await fetch("/api/migrate", {
      method: "POST", headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ action: "rollback" }),
    });
    const data = await r.json().catch(() => ({}));
    toast(r.ok ? "已回滚" : (data.detail || "回滚失败"));
    await refreshSetupStatus();
    await loadDicts();
    renderManager();
    renderSettings();
  }));
  dataNodes.push(dataActions);
  if (state.removedDicts.length) {
    const h = document.createElement("div");
    h.className = "detail-label";
    h.textContent = "已移除/忽略的词典";
    dataNodes.push(h);
    state.removedDicts.forEach((item) => {
      const row = document.createElement("div");
      row.className = "settings-line";
      const name = document.createElement("span");
      name.textContent = item.name;
      row.appendChild(name);
      row.appendChild(settingsButton("恢复", "link-btn", async () => {
        const r = await fetch("/api/dictionaries/restore", {
          method: "POST", headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ids: [item.id] }),
        });
        if (!r.ok) { toast("恢复失败"); return; }
        await loadDicts(); renderManager(); await refreshSetupStatus(); renderSettings();
        toast("已恢复词典");
      }));
      row.appendChild(settingsButton("允许重新发现", "link-btn", async () => {
        await fetch("/api/dictionaries/allow-rediscover", {
          method: "POST", headers: { "Content-Type": "application/json" },
          body: JSON.stringify({ ids: [item.id] }),
        });
        await refreshSetupStatus(); renderSettings();
        toast("下次扫描可重新导入");
      }));
      dataNodes.push(row);
    });
  }
  body.appendChild(settingsSection("数据维护", dataNodes, "settings-sec-data"));

  body.appendChild(settingsSection("关于", [
    settingHint("Touitsu 統一辞書 · 本地优先；源词典只读，删除只影响词典库注册。"),
  ]));
}
$("#btn-settings").onclick = () => openSettings();
$("#settings-close").onclick = closeSettings;

async function maybeShowSetup() {
  if (localStorage.getItem("touitsu.setup.dismissed") === "1") return;
  let st = null;
  try { st = await (await fetch("/api/setup/status")).json(); } catch { return; }
  if (st && st.dictionaries && st.dictionaries.total > 0) return;
  const status = $("#setup-status");
  if (st) {
    const uni = st.unidic || {};
    const deps = st.dependencies || {};
    const uniState = !uni.valid
      ? "未配置（可选）"
      : (uni.backend
        ? `可用（实际后端：${uni.backend}${uni.fallback_used ? `，已从 ${uni.configured_backend} 回退` : ""}）`
        : "路径有效，但未检测到可用后端");
    status.textContent = `当前词典 ${st.dictionaries.total} 部 · UniDic ${uniState} · fugashi ${deps.fugashi ? "已安装" : "未安装（可选）"} · MeCab ${deps.mecab ? "已安装" : "未安装（可选）"}`;
  }
  $("#setup-modal").classList.remove("hidden");
}
function closeSetup() {
  $("#setup-modal").classList.add("hidden");
  localStorage.setItem("touitsu.setup.dismissed", "1");
}
$("#setup-close").onclick = closeSetup;
$("#setup-later").onclick = closeSetup;
$("#setup-settings").onclick = () => { closeSetup(); openSettings(); };
$("#setup-add").onclick = () => {
  closeSetup();
  switchTab("manage");
  openAddModal();
};

/* ---- hot-add modal (single entry) ---- */

/* ---- hot-add modal (single entry) ---- */
function openAddModal(initialPath) {
  $("#add-modal").classList.remove("hidden");
  // Source-root registration scans the whole folder, so it must be an
  // explicit choice every time (the old checked default surprised users).
  $("#add-source-root").checked = false;
  $("#add-source-warning").classList.add("hidden");
  if (typeof initialPath === "string" && initialPath) {
    $("#add-path").value = initialPath;
  }
  $("#add-path").focus();
}
function closeAddModal() {
  $("#add-modal").classList.add("hidden");
  state.addPreview = null;
  state.addFolder = "";
  $("#add-preview").innerHTML = "";
  $("#add-batch").classList.add("hidden");
  $("#add-error").classList.add("hidden");
  $("#add-import").disabled = true;
}
async function scanAdd() {
  const path = $("#add-path").value.trim();
  if (!path) return;
  return withBusyButton($("#add-scan"), async () => {
    $("#add-error").classList.add("hidden");
    $("#add-preview").textContent = "扫描中…";
    let r;
    try {
      r = await fetch("/api/scan", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ path }),
      });
    } catch {
      $("#add-preview").innerHTML = "";
      return;
    }
    if (!r.ok) {
      const e = await r.json().catch(() => ({}));
      $("#add-error").textContent = e.detail || "扫描失败";
      $("#add-error").classList.remove("hidden");
      $("#add-preview").innerHTML = "";
      $("#add-import").disabled = true;
      return;
    }
    const data = await r.json();
    state.addPreview = data.items;
    state.addFolder = data.folder;
    renderAddPreview();
  }, "扫描中…");
}
function addPreviewBoxes() {
  return [...document.querySelectorAll("#add-preview input[type=checkbox]")];
}
function updateAddBatch() {
  const boxes = addPreviewBoxes();
  const checked = boxes.filter((b) => b.checked).length;
  const batch = $("#add-batch");
  if (batch) batch.classList.toggle("hidden", !boxes.length);
  const count = $("#add-selected-count");
  if (count) count.textContent = `已选 ${checked} / ${boxes.length} 部`;
  $("#add-import").disabled = checked === 0;
}
function setAddSelection(mode) {
  addPreviewBoxes().forEach((box) => {
    const item = state.addPreview[+box.dataset.idx] || {};
    if (mode === "all") box.checked = true;
    else if (mode === "none") box.checked = false;
    else if (mode === "new") box.checked = !item.conflict;
    else if (mode === "invert") box.checked = !box.checked;
  });
  updateAddBatch();
}
function renderAddPreview() {
  const box = $("#add-preview");
  box.innerHTML = "";
  state.addPreview.forEach((item, idx) => {
    const row = document.createElement("label");
    row.className = "preview-row";
    const cb = document.createElement("input");
    cb.type = "checkbox";
    cb.checked = !item.conflict;
    cb.dataset.idx = idx;
    cb.onchange = updateAddBatch;
    row.appendChild(cb);
    const nm = document.createElement("span");
    nm.className = "name";
    nm.textContent = item.name;
    row.appendChild(nm);
    const group = document.createElement("span");
    group.className = "hint";
    group.textContent = "分组：" + ((item.groups || []).join("、") || "未分组");
    row.appendChild(group);
    const chips = document.createElement("span");
    chips.className = "card-chips";
    (item.tags || []).forEach((t) => {
      const c = document.createElement("span");
      c.className = "tag";
      const dd = applyChipColor(c, t);
      c.textContent = dd.label;
      chips.appendChild(c);
    });
    row.appendChild(chips);
    if (item.conflict) {
      const badge = document.createElement("span");
      badge.className = "conflict-badge";
      badge.textContent = item.conflict === "duplicate" ? "重复"
        : item.conflict === "ignored" ? "已移除/忽略" : "重名";
      row.appendChild(badge);
    }
    box.appendChild(row);
  });
  updateAddBatch();
}
async function importAdd() {
  const boxes = [...document.querySelectorAll("#add-preview input[type=checkbox]")];
  const items = boxes.filter((b) => b.checked).map((b) => state.addPreview[+b.dataset.idx]);
  if (!items.length) {
    toast("未选择词典");
    return;
  }
  let r;
  try {
    r = await fetch("/api/import", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({
        folder: state.addFolder,
        ids: items.map((it) => it.id),
        conflict: $("#add-conflict").value,
      }),
    });
  } catch {
    return;
  }
  if (!r.ok) {
    const err = await r.json().catch(() => ({}));
    $("#add-error").textContent = err.detail || "导入失败";
    $("#add-error").classList.remove("hidden");
    return;
  }
  const res = await r.json();
  let sourceWarning = "";
  const addSourceRoot = $("#add-source-root").checked;
  if (addSourceRoot && state.addFolder) {
    const unselected = Math.max(0, (state.addPreview || []).length - items.length);
    if (unselected > 0 && !window.confirm(
      `“加入词典源”会扫描整个文件夹，未勾选的 ${unselected} 部词典也会被注册。继续？`
    )) {
      sourceWarning = "；已取消加入词典源";
      return finishImport();
    }
    const roots = [...new Set([...(state.config.source_roots || []), state.addFolder])];
    try {
      const cr = await fetch("/api/config", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ source_roots: roots }),
      });
      if (!cr.ok) {
        const err = await cr.json().catch(() => ({}));
        sourceWarning = "；未能加入词典源：" + (err.detail || "保存失败");
      } else {
        const cfg = await cr.json();
        state.config = cfg;
        const added = (cfg.scanned && cfg.scanned.added) || 0;
        if (added) sourceWarning = `；词典源新增 ${added} 部`;
        if (cfg.warnings && cfg.warnings.length) {
          sourceWarning += "；" + cfg.warnings.join("；");
        }
      }
    } catch {
      sourceWarning = "；未能加入词典源（网络错误）";
    }
  }
  const finishImport = async () => {
    closeAddModal();
    await loadDicts();
    renderManager();
    toast(
      `导入 ${res.imported} 部，跳过 ${res.skipped}，覆盖 ${res.overwritten}${sourceWarning}`,
      { label: "去查词", fn: () => switchTab("search") }
    );
    (res.ids || []).forEach((id) => {
      const card = document.querySelector(`.dict-card[data-id="${id}"]`);
      if (card) {
        card.classList.add("hot-added");
        setTimeout(() => card.classList.remove("hot-added"), 1600);
      }
    });
    if (res.ids && res.ids.length) {
      fetch("/api/jobs/index", {
        method: "POST",
        headers: { "Content-Type": "application/json" },
        body: JSON.stringify({ ids: res.ids }),
      }).then(async (jr) => {
        if (!jr.ok) {
          toast("索引启动失败，可在设置中重试", {
            label: "打开设置", fn: () => openSettings("settings-sec-data"),
          });
          return;
        }
        const data = await jr.json().catch(() => ({}));
        if (data.job_id) trackSettingsJob(data.job_id, "导入索引", data.queued);
        toast(
          data.queued ? "索引任务已排队" : "后台正在建立词典索引",
          { label: "查看进度", fn: () => openSettings("settings-sec-data") }
        );
      }).catch(() => toast("索引启动失败，可在设置中重试", {
        label: "打开设置", fn: () => openSettings("settings-sec-data"),
      }));
    }
  };
  return finishImport();
}

$("#btn-add-dict").onclick = () => openAddModal();
$("#add-close").onclick = closeAddModal;
$("#add-browse").onclick = () => openFolderPicker((path) => { $("#add-path").value = path; }, $("#add-path").value.trim());
$("#add-scan").onclick = scanAdd;
$("#add-import").onclick = () => withBusyButton($("#add-import"), importAdd, "导入中…");
$("#add-select-all").onclick = () => setAddSelection("all");
$("#add-select-none").onclick = () => setAddSelection("none");
$("#add-select-new").onclick = () => setAddSelection("new");
$("#add-select-invert").onclick = () => setAddSelection("invert");
$("#add-source-root").onchange = () => {
  $("#add-source-warning").classList.toggle(
    "hidden", !$("#add-source-root").checked
  );
};
$("#add-path").addEventListener("keydown", (e) => {
  if (e.key === "Enter") scanAdd();
});
$("#lib-filter").oninput = (e) => {
  state.libFilter = e.target.value;
  renderManager();
};
$("#batch-enable").onclick = () => withBusyButton($("#batch-enable"), () => batchSet(true));
$("#batch-disable").onclick = () => withBusyButton($("#batch-disable"), () => batchSet(false));

$("#tab-search").onclick = () => switchTab("search");
$("#tab-manage").onclick = () => switchTab("manage");
$("#tab-repair").onclick = () => switchTab("repair");
function switchTab(name) {
  if (state.explore.open) closeExplore({ restoreFocus: false });
  hideTrailPop(false);
  ["search", "manage", "repair"].forEach((t) => {
    $("#tab-" + t).classList.toggle("active", name === t);
    $("#view-" + t).classList.toggle("hidden", name !== t);
  });
  if (name === "manage") renderManager();
  if (name === "repair") renderRepairDicts();
  updateFloatNav();
  renderSideIndex();
}

/* ---- repair workbench ---- */
function renderRepairDicts() {
  const sel = $("#repair-dict");
  const cur = sel.value;
  sel.innerHTML = "";
  state.dicts.forEach((d) => {
    const o = document.createElement("option");
    o.value = d.id;
    o.textContent = d.name;
    sel.appendChild(o);
  });
  if (cur) sel.value = cur;
}
function renderFindings(report) {
  const box = $("#repair-findings");
  box.innerHTML = "";
  const head = document.createElement("div");
  head.className = "empty-h";
  head.textContent = `词条 ${report.total_entries} · 链接 ${report.total_links}`;
  box.appendChild(head);
  report.findings.forEach((f) => {
    const row = document.createElement("div");
    row.className = "finding" + (f.count ? " has-issue" : "");
    const label = document.createElement("span");
    label.className = "finding-label";
    label.textContent = f.label;
    const count = document.createElement("span");
    count.className = "finding-count";
    count.textContent = f.count;
    row.append(label, count);
    if (f.count && f.samples.length) {
      const s = document.createElement("div");
      s.className = "finding-samples";
      s.textContent = f.samples.slice(0, 5).join("；");
      row.appendChild(s);
    }
    box.appendChild(row);
  });
  $("#btn-repair").disabled = false;
}
let repairJobId = null;
let repairRetry = null;

function renderRepairProgress(job) {
  const wrap = $("#repair-progress");
  wrap.classList.remove("hidden");
  const pct = Math.max(0, Math.min(100, Number(job.percent) || 0));
  $("#repair-progress-phase").textContent = job.phase || "处理中…";
  $("#repair-progress-pct").textContent = pct ? `${Math.round(pct)}%` : "";
  $("#repair-progress-text").textContent = job.total
    ? `已扫描 ${job.done} / ${job.total} 词条`
    : (job.message || "");
  const bar = $("#repair-progress-bar");
  bar.style.width = pct + "%";
  bar.parentElement.setAttribute("aria-valuenow", String(Math.round(pct)));
  $("#repair-cancel").classList.toggle(
    "hidden", !["running", "queued", "cancelling"].includes(job.state)
  );
  $("#repair-cancel").disabled = job.state !== "running";
  $("#repair-retry").classList.toggle("hidden", !["error", "cancelled"].includes(job.state));
}
function clearRepairProgress() {
  $("#repair-progress").classList.add("hidden");
  $("#repair-cancel").classList.add("hidden");
  $("#repair-retry").classList.add("hidden");
}
state.activeJobs = new Set();
state.lastSettingsJobText = "";

function updateJobIndicator() {
  const dot = $("#settings-job-dot");
  const btn = $("#btn-settings");
  const busy = state.activeJobs && state.activeJobs.size > 0;
  if (dot) dot.classList.toggle("hidden", !busy);
  if (btn) {
    btn.title = busy && state.lastSettingsJobText
      ? `设置（后台任务进行中：${state.lastSettingsJobText}）`
      : "设置";
  }
}

async function withBusyButton(btn, fn, busyLabel) {
  if (btn && btn.disabled) return;
  const origText = btn ? btn.textContent : "";
  if (btn) {
    btn.disabled = true;
    if (busyLabel) btn.textContent = busyLabel;
  }
  try {
    return await fn();
  } finally {
    if (btn) {
      btn.disabled = false;
      if (busyLabel) btn.textContent = origText;
    }
  }
}

async function pollJob(jobId, onUpdate, onDone, onError) {
  let stopped = false;
  state.activeJobs.add(jobId);
  updateJobIndicator();
  const finish = (cb, arg) => {
    stopped = true;
    state.activeJobs.delete(jobId);
    updateJobIndicator();
    cb(arg);
  };
  const tick = async () => {
    if (stopped) return;
    try {
      const r = await fetch("/api/jobs/" + encodeURIComponent(jobId));
      if (!r.ok) throw new Error((await r.json().catch(() => ({}))).detail || "任务已失效");
      const job = await r.json();
      onUpdate(job);
      if (job.state === "done") { finish(onDone, job); return; }
      if (job.state === "error" || job.state === "cancelled") {
        finish(onError, job);
        return;
      }
      setTimeout(tick, 350);
    } catch (err) {
      finish(onError, { state: "error", error: err.message || String(err), phase: "任务已失效" });
    }
  };
  tick();
}
function startRepairJob(kind, id, body, label) {
  if (repairJobId) return;
  const url = kind === "diagnose"
    ? `/api/jobs/repair/diagnose/${id}`
    : `/api/jobs/repair/${id}`;
  $("#repair-result").innerHTML = "";
  $("#btn-diagnose").disabled = true;
  $("#btn-repair").disabled = true;
  $("#repair-progress-phase").textContent = label;
  $("#repair-progress-text").textContent = "";
  repairRetry = () => startRepairJob(kind, id, body, label);
  fetch(url, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: body ? JSON.stringify(body) : undefined,
  }).then(async (r) => {
    if (!r.ok) throw new Error((await r.json().catch(() => ({}))).detail || "任务启动失败");
    return r.json();
  }).then(({ job_id }) => {
    repairJobId = job_id;
    pollJob(job_id, renderRepairProgress, (job) => {
      repairJobId = null;
      $("#btn-diagnose").disabled = false;
      if (kind === "diagnose") {
        renderFindings(job.result);
        $("#btn-repair").disabled = false;
        toast("诊断完成");
      } else {
        const changed = repairHasChanges(job.result);
        const unresolved = repairUnresolved(job.result);
        renderRepairResult(job.result);
        toast(changed
          ? (unresolved
            ? `修复完成，已生成新 mdx；${unresolved} 条链接未修复`
            : "修复完成，已生成新 mdx")
          : "修复未产生计数变化，请检查结果与未修复项");
      }
    }, (job) => {
      repairJobId = null;
      $("#btn-diagnose").disabled = false;
      $("#btn-repair").disabled = kind === "repair";
      $("#repair-progress-phase").textContent = job.state === "cancelled" ? "已取消" : "失败";
      $("#repair-progress-text").textContent = job.error || "请重试";
      $("#repair-retry").classList.remove("hidden");
      toast(job.state === "cancelled" ? "已取消操作" : (job.error || "操作失败"));
    });
  }).catch((err) => {
    repairJobId = null;
    $("#btn-diagnose").disabled = false;
    $("#repair-progress").classList.remove("hidden");
    $("#repair-progress-phase").textContent = "失败";
    $("#repair-progress-text").textContent = err.message || String(err);
    $("#repair-retry").classList.remove("hidden");
    toast(err.message || "任务启动失败");
  });
}
function repairHasChanges(res) {
  if (!res) return false;
  if (res.entries_before !== res.entries_after) return true;
  const before = res.before && res.before.findings ? res.before.findings : [];
  const after = res.after && res.after.findings ? res.after.findings : [];
  return after.some((f) => {
    const b = before.find((x) => x.id === f.id);
    return !b || b.count !== f.count;
  });
}
function repairUnresolved(res) {
  return Object.values((res && res.stats) || {}).reduce(
    (n, s) => n + (Number(s.unresolved) || 0), 0
  );
}
function renderRepairResult(res) {
  const box = $("#repair-result");
  box.innerHTML = "";
  const changed = repairHasChanges(res);
  const unresolved = repairUnresolved(res);
  const h = document.createElement("div");
  h.className = "empty-h";
  h.textContent = (changed ? "修复完成" : "未产生计数变化")
    + (unresolved ? `（${unresolved} 条链接未修复）` : "")
    + `：词条 ${res.entries_before} → ${res.entries_after}`;
  box.appendChild(h);
  const cmp = document.createElement("div");
  cmp.className = "repair-cmp";
  (res.after.findings || []).forEach((f) => {
    const before = (res.before.findings || []).find((b) => b.id === f.id);
    const row = document.createElement("div");
    row.className = "finding";
    row.textContent = `${f.label}：${before ? before.count : "?"} → ${f.count}`;
    cmp.appendChild(row);
  });
  box.appendChild(cmp);
  const statText = Object.entries(res.stats || {}).map(([op, s]) =>
    `${op}：已修复 ${s.rewritten ?? s.removed ?? 0}，未修复/未解析 ${s.unresolved ?? 0}`
  ).join("；");
  if (statText) {
    const st = document.createElement("div");
    st.className = "detail-help";
    st.textContent = statText;
    box.appendChild(st);
  }
  if (res.warnings && res.warnings.length) {
    const warn = document.createElement("div");
    warn.className = "finding-samples";
    warn.textContent = `注意：${res.warnings.join("；")}`;
    box.appendChild(warn);
  }
  const out = document.createElement("div");
  out.className = "card-path";
  out.textContent = "输出：" + res.output_path;
  box.appendChild(out);
  const importBtn = document.createElement("button");
  importBtn.className = "link-btn";
  importBtn.textContent = "导入修复结果到词典库";
  importBtn.onclick = () => {
    const dir = String(res.output_path || "").replace(/[\\/][^\\/]+$/, "");
    if (!dir) return;
    switchTab("manage");
    openAddModal();
    $("#add-path").value = dir;
    scanAdd();
  };
  box.appendChild(importBtn);
}
$("#btn-diagnose").onclick = () => {
  const id = $("#repair-dict").value;
  if (!id) return;
  $("#repair-result").innerHTML = "";
  $("#repair-findings").innerHTML = "";
  startRepairJob("diagnose", id, null, "诊断中…");
};
$("#btn-repair").onclick = () => {
  const id = $("#repair-dict").value;
  const ops = [...document.querySelectorAll(".repair-op:checked")].map((c) => c.value);
  if (!id || !ops.length) { toast("请选择词典与修复算子"); return; }
  startRepairJob("repair", id, { ops }, "修复打包中…");
};
$("#repair-cancel").onclick = () => {
  if (repairJobId) fetch("/api/jobs/" + repairJobId + "/cancel", { method: "POST" }).catch(() => {});
};
$("#repair-retry").onclick = () => {
  if (repairRetry) repairRetry();
};

$("#btn-theme").onclick = () => {
  const next = resolveTheme() === "dark" ? "light" : "dark";
  state.ui.themeMode = next;
  state.ui.theme = next;
  saveUI();
  applyTheme();
};
function renderResultView() {
  document.querySelectorAll("#result-view button").forEach((b) => {
    b.classList.toggle("on", b.dataset.view === state.ui.resultView);
  });
}
function switchResultView(view) {
  if (!view || state.ui.resultView === view) return;
  state.ui.resultView = view;
  saveUI();
  renderResultView();
  if (state.lastResultData && state.lastQuery === $("#query").value.trim()) {
    renderResults(state.lastResultData);
    renderSideIndex();
  } else {
    rerunIfQuery();
  }
}
document.querySelectorAll("#result-view button").forEach((b) => {
  b.onclick = () => switchResultView(b.dataset.view);
});
$("#fold-all").onclick = () => {
  const clusters = [...document.querySelectorAll("#results .cluster")];
  const sections = [...document.querySelectorAll("#results .dict-section")];
  const anyOpen = clusters.some((c) => !c.classList.contains("collapsed"));
  clusters.forEach((c) => {
    c.classList.toggle("collapsed", anyOpen);
    c.querySelector(".cluster-head")?.setAttribute("aria-expanded", anyOpen ? "false" : "true");
    const arrow = c.querySelector(".cluster-head .arrow");
    if (arrow) arrow.textContent = anyOpen ? "▶" : "▼";
  });
  sections.forEach((s) => {
    s.classList.toggle("collapsed", anyOpen);
    const head = s.querySelector(".dict-head");
    head?.setAttribute("aria-expanded", anyOpen ? "false" : "true");
    const arrow = s.querySelector(".arrow");
    if (arrow) arrow.textContent = anyOpen ? "▶" : "▼";
  });
  $("#fold-all").textContent = anyOpen ? "全部展开" : "全部收起";
  if (!anyOpen) document.querySelectorAll("#results iframe").forEach((f) => f.contentWindow.postMessage({ type: "remeasure" }, "*"));
  document.querySelectorAll("#results .cluster").forEach(scheduleMasonry);
};
function isShown(sel) {
  const el = typeof sel === "string" ? $(sel) : sel;
  return !!(el && !el.classList.contains("hidden"));
}
function closeTopEscapeLayer() {
  if (isShown("#palette")) { closePalette(); return true; }
  if (isShown("#folder-modal")) { closeFolderPicker(); return true; }
  if (isShown("#delete-modal")) { closeDeleteModal(); return true; }
  if (isShown("#add-modal")) { closeAddModal(); return true; }
  if (isShown("#setup-modal")) { closeSetup(); return true; }
  if (isShown("#entry-panel")) { closeEntryPanel(); return true; }
  if (isShown("#dict-panel")) { closeDictPanel(); return true; }
  if (isShown("#settings-panel")) { closeSettings(); return true; }
  if (isShown(recommendPeekEl())) { hideRecommendPeek(); return true; }
  if (isShown("#trail-pop")) { hideTrailPop(); return true; }
  const pop = selPopRoot();
  if (isShown(pop)) {
    if (isShown(selPeekEl())) { hideSelPeek(); return true; }
    const reading = selReadingEl();
    if (reading && reading.classList.contains("expanded")) {
      toggleSelRibbon(false);
      return true;
    }
    hideSelBubble();
    return true;
  }
  if (state.explore && state.explore.open) { closeExplore(); return true; }
  if (suggestVisible()) { hideSuggest(); return true; }
  if (state.libSelectMode) { setSelectMode(false); return true; }
  if (isShown("#advanced")) { setAdvanced(false); return true; }
  return false;
}
document.addEventListener("keydown", (e) => {
  const inField = /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName);
  if (e.key === "Escape") {
    if (closeTopEscapeLayer()) e.preventDefault();
    return;
  }
  if ((e.ctrlKey || e.metaKey) && e.key.toLowerCase() === "k") {
    e.preventDefault();
    openPalette();
    return;
  }
  if (e.key === "/" && !inField) {
    e.preventDefault();
    switchTab("search");
    $("#query").focus();
  } else if (e.altKey && e.key === "ArrowLeft") {
    e.preventDefault();
    navBack();
  } else if (e.altKey && e.key === "ArrowRight") {
    e.preventDefault();
    navForward();
  } else if (!inField && !e.ctrlKey && !e.metaKey && !e.altKey
      && (e.key === "ArrowLeft" || e.key === "ArrowRight")) {
    const overlayOpen =
      (state.explore && state.explore.open) ||
      isShown("#trail-pop") ||
      isShown(recommendPeekEl()) ||
      isShown(selPopRoot()) ||
      [...document.querySelectorAll(".modal, .entry-panel")].some(isShown);
    if (!overlayOpen && !$("#view-search").classList.contains("hidden")) {
      e.preventDefault();
      if (e.key === "ArrowLeft") navBack(); else navForward();
    }
  }
});

/* ---- command palette (Ctrl+K) ---- */
const COMMANDS = [
  { id: "search", label: "聚焦搜索框", keywords: "search focus 搜索", run: () => { switchTab("search"); $("#query").focus(); } },
  { id: "recommend", label: "打开今日词单", keywords: "daily recommend 今日词单 推荐", run: () => { switchTab("search"); toggleRecommendShelf(true); } },
  { id: "explore", label: "类语探索", keywords: "explore thesaurus 类语 探索", run: openExplore },
  { id: "clipboard", label: "剪贴板查词", keywords: "clipboard paste 剪贴板", run: clipboardLookup },
  { id: "library", label: "打开词典库", keywords: "library 词典库", run: () => switchTab("manage") },
  { id: "repair", label: "打开修复词典", keywords: "repair 修复 修复词典", run: () => switchTab("repair") },
  { id: "settings", label: "打开设置", keywords: "settings config 设置 配置 unidic", run: () => openSettings() },
  { id: "filter", label: "展开/收起筛选面板", keywords: "filter advanced 筛选 标签 匹配", run: () => { switchTab("search"); $("#btn-advanced").click(); } },
  { id: "add", label: "添加词典", keywords: "add import 添加", run: () => { switchTab("manage"); openAddModal(); } },
  { id: "theme", label: "切换深色/浅色", keywords: "dark theme 深色", run: () => $("#btn-theme").click() },
  { id: "fold-all", label: "全部收起 / 展开结果", keywords: "fold collapse expand 收起 展开 折叠", run: () => { switchTab("search"); $("#fold-all").click(); } },
  { id: "clear-tags", label: "清空标签", keywords: "clear tags 清空", run: () => { state.ui.selectedTags = []; saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery(); } },
  { id: "all-tags", label: "全选标签", keywords: "all tags 全选", run: () => { if (state.ui.tagSelectMode === "single") return; state.ui.selectedTags = TouitsuTags.selectAll(allTagIds()); saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery(); } },
  { id: "reset-mode", label: "重置匹配模式", keywords: "reset mode 重置", run: () => { state.ui.matchMode = "full"; saveUI(); renderMatchMode(); rerunIfQuery(); } },
  { id: "cluster", label: "结果并置视图", keywords: "cluster 并置", run: () => switchResultView("cluster") },
  { id: "list", label: "结果列表视图", keywords: "list 列表", run: () => switchResultView("list") },
  { id: "graph", label: "结果星图视图", keywords: "graph 星图 关系", run: () => switchResultView("graph") },
  { id: "back", label: "后退", keywords: "back 后退", run: navBack },
  { id: "forward", label: "前进", keywords: "forward 前进", run: navForward },
];
let paletteSel = 0;
function openPalette() {
  $("#palette").classList.remove("hidden");
  $("#palette-input").value = "";
  paletteSel = 0;
  renderPalette();
  $("#palette-input").focus();
}
function closePalette() {
  $("#palette").classList.add("hidden");
}
function renderPalette() {
  const list = TouitsuCommands.filterCommands(COMMANDS, $("#palette-input").value);
  const box = $("#palette-list");
  box.innerHTML = "";
  if (paletteSel >= list.length) paletteSel = 0;
  list.forEach((c, i) => {
    const row = document.createElement("div");
    row.className = "palette-item" + (i === paletteSel ? " sel" : "");
    row.textContent = c.label;
    row.onclick = () => { closePalette(); c.run(); };
    box.appendChild(row);
  });
  box._list = list;
}
$("#palette-input").addEventListener("input", () => { paletteSel = 0; renderPalette(); });
$("#palette-input").addEventListener("keydown", (e) => {
  const list = $("#palette-list")._list || [];
  if (e.key === "ArrowDown") { e.preventDefault(); paletteSel = TouitsuCommands.moveSelection(paletteSel, 1, list.length); renderPalette(); }
  else if (e.key === "ArrowUp") { e.preventDefault(); paletteSel = TouitsuCommands.moveSelection(paletteSel, -1, list.length); renderPalette(); }
  else if (e.key === "Enter") { e.preventDefault(); const c = list[paletteSel]; if (c) { closePalette(); c.run(); } }
  else if (e.key === "Escape") { e.stopPropagation(); closePalette(); }
});
$("#palette").onclick = (e) => { if (e.target.id === "palette") closePalette(); };

/* Edge extension deep link: /?q=word&trim=1. Runs after dictionary
 * metadata loads so result cards can resolve their dictionary, and skips
 * the recommendation job because the search view replaces the shelf. */
function consumeLookupDeepLink() {
  const params = new URLSearchParams(location.search);
  const raw = params.get("q");
  if (raw == null) return false;
  const word = TouitsuState.cleanSelection(raw);
  if (!word) return false;
  const trim = params.get("trim") === "1" || params.get("trim") === "true";
  $("#query").value = word;
  switchTab("search");
  // trim=1 mirrors the in-app selection bubble; trim=0 mirrors Peek's
  // "打开完整词条" (a normal lookup, not a selection fallback).
  doSearch(word, { record: true, fromSelection: trim, trim, keepScroll: true });
  return true;
}

applyTheme();
initConsoleChrome();
renderResultView();
applyAdvancedPreference();
applySuggestMode();
renderTagSelectMode();
updateFloatNav();
window.addEventListener("resize", () => {
  if (!state.ui.advancedTouched) applyAdvancedPreference();
  const rp = recommendPeekEl();
  if (rp && !rp.classList.contains("hidden") && state.recommendPeek.anchor) {
    positionRecommendPeek(state.recommendPeek.anchor);
  }
});
$("#use-deinflect").checked = state.ui.useDeinflect;
$("#use-deinflect").onchange = (e) => {
  state.ui.useDeinflect = e.target.checked;
  updateFilterToggleBadge();
  saveUI();
  rerunIfQuery();
};
loadDicts().then(() => {
  if (consumeLookupDeepLink()) return;
  if (state.dicts.some((d) => d.enabled)) loadRecommendations();
}).catch(() => {
  // A failed dictionary load should still surface the deep-linked query;
  // doSearch will render the service error instead of leaving a blank tab.
  consumeLookupDeepLink();
});
loadConfig();
maybeShowSetup();

$("#pair-submit").onclick = async () => {
  const tok = $("#pair-token").value.trim();
  if (!tok) return;
  try {
    const r = await fetch("/api/pair", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ token: tok }),
    });
    if (!r.ok) {
      const err = await r.json().catch(() => ({}));
      toast(err.detail || "配对失败：token 不正确");
      return;
    }
    $("#pair-token").value = "";
    state.readOnly = false;
    state.network.paired = true;
    document.body.classList.remove("readonly");
    renderPairBanner();
    toast("已配对，写操作已解锁");
  } catch {
    toast("配对失败：服务未响应");
  }
};
