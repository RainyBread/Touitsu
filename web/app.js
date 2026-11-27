const state = {
  dicts: [],
  tagRegistry: {},
  ui: loadUI(),
  anchor: null,
  libSelection: new Set(),
  libFilter: "",
  shelfCollapsed: {},
  addPreview: null,
  history: TouitsuHistory.empty(),
};
const $ = (sel) => document.querySelector(sel);

function applyTheme() {
  const dark = state.ui.theme === "dark";
  document.documentElement.dataset.theme = dark ? "dark" : "";
  const b = $("#btn-theme");
  if (b) {
    b.classList.toggle("on", dark);
    b.setAttribute("aria-checked", dark ? "true" : "false");
    b.querySelector(".theme-switch-icon").textContent = dark ? "☀" : "☾";
  }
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
  if (q) doSearch(q, false);
}

/* ---- network mode / pairing / config ---- */
state.config = { ranking: { frequency: { enabled: false } } };
state.network = { mode: "localhost", pairing_required: false };
state.remote = false;
state.readOnly = false;

const _origFetch = window.fetch.bind(window);
window.fetch = (url, opts = {}) => {
  const method = (opts.method || "GET").toUpperCase();
  const u = typeof url === "string" ? url : (url.url || "");
  const isWrite = u.startsWith("/api/") && method !== "GET" && u !== "/api/scan";
  if (isWrite && state.readOnly) {
    toast("只读模式：请先配对设备");
    return Promise.reject(new Error("readonly"));
  }
  if (isWrite && state.remote) {
    if (!window.confirm("确认执行此写操作？")) return Promise.reject(new Error("cancelled"));
    opts.headers = Object.assign({}, opts.headers, {
      "X-Touitsu-Token": localStorage.getItem("touitsu.token") || "",
    });
  }
  return _origFetch(url, opts);
};

async function loadConfig() {
  try { state.config = await (await _origFetch("/api/config")).json(); } catch {}
  try { state.network = await (await _origFetch("/api/network")).json(); } catch {}
  const h = location.hostname;
  state.remote = !["localhost", "127.0.0.1", "::1", ""].includes(h);
  const paired = !!localStorage.getItem("touitsu.token");
  state.readOnly = state.remote && state.network.pairing_required && !paired;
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
function idleFetchFrequency(q) {
  if (!(state.config.ranking && state.config.ranking.frequency.enabled)) return;
  const run = async () => {
    try {
      const data = await (await _origFetch("/api/ranking/frequency?q=" + encodeURIComponent(q))).json();
      const box = $("#suggest");
      if (!data.enabled || !data.items.length || box.classList.contains("hidden")) return;
      const old = box.querySelector(".freq-ref");
      if (old) old.remove();
      const sec = document.createElement("div");
      sec.className = "freq-ref";
      const h = document.createElement("div");
      h.className = "freq-ref-h";
      h.textContent = "词频参考（异步 · 仅参考 · 不参与排序）";
      sec.appendChild(h);
      data.items.forEach((it) => {
        const row = document.createElement("div");
        row.className = "freq-ref-item";
        row.textContent = `${it.headword} · ${it.count} 部`;
        row.title = "点击直接查词";
        row.onclick = () => {
          $("#query").value = it.headword;
          box.classList.add("hidden");
          doSearch(it.headword);
        };
        sec.appendChild(row);
      });
      box.appendChild(sec);
    } catch {}
  };
  // Defer until after the popup paints; setTimeout fires even in background
  // tabs (requestIdleCallback is throttled there), so reference never blocks
  // or stalls the candidate hot path.
  setTimeout(run, 150);
}

const INJECT = `<script>
(function () {
  function post(m) { parent.postMessage(m, '*'); }
  function measure() {
    var de = document.documentElement, b = document.body;
    if (de) de.style.height = 'auto';
    if (b) b.style.height = 'auto';
    // Full document scroll height (includes body margin); body.scrollHeight
    // alone misses the margin and leaves a ~16px gap -> spurious scrollbar.
    var h = de ? de.scrollHeight : 0;
    if (b && b.scrollHeight > h) h = b.scrollHeight;
    post({ type: 'measure', height: h });
  }
  document.addEventListener('click', function (e) {
    var a = e.target.closest ? e.target.closest('a') : null;
    if (!a) return;
    var entry = a.getAttribute('data-entry');
    if (entry) { e.preventDefault(); post({ type: 'entry', word: entry }); return; }
    var href = a.getAttribute('href') || '';
    if (href.indexOf('/api/resource/') === 0 && /\\.(mp3|wav|ogg|m4a|spx|aac|opus)(\\?|$)/i.test(href)) {
      e.preventDefault(); post({ type: 'audio', url: href });
    }
  });
  document.addEventListener('mouseup', function () {
    var sel = window.getSelection ? window.getSelection() : null;
    var text = sel ? String(sel) : '';
    if (text && text.trim()) {
      var r = sel.rangeCount ? sel.getRangeAt(0).getBoundingClientRect() : null;
      post({ type: 'selection', text: text, rect: r ? { left: r.left, top: r.top, right: r.right, bottom: r.bottom, width: r.width, height: r.height } : null });
    }
  });
  if (document.readyState === 'complete') measure();
  else window.addEventListener('load', measure);
  if (window.ResizeObserver && document.body) {
    new ResizeObserver(function () { measure(); }).observe(document.body);
  }
  setTimeout(measure, 300);
  setTimeout(measure, 1200);
})();
<\/script>`;

/* P2-8: normalize dictionary media + isolate color-scheme inside each iframe.
 * Prevents oversized images/audio/SVG and dictionary dark-mode bleed. */
const NORMALIZE_CSS = `<style>
html{color-scheme:light}
img,svg,video,canvas{max-width:100%;height:auto}
audio{max-width:100%;width:280px;height:32px}
table{max-width:100%}
body{overflow-wrap:break-word}
</style>`;

let audioEl = null;
function playAudio(url) {
  if (!audioEl) audioEl = new Audio();
  audioEl.src = url;
  audioEl.play().catch(() => toast("音频播放失败"));
}
function toast(msg) {
  const t = $("#toast");
  t.textContent = msg;
  t.classList.remove("hidden");
  clearTimeout(t._timer);
  t._timer = setTimeout(() => t.classList.add("hidden"), 2200);
}

let lastMouse = { x: 0, y: 0 };
document.addEventListener("mousemove", (e) => { lastMouse = { x: e.clientX, y: e.clientY }; });
function showSelBubble(text, rect) {
  const b = $("#sel-bubble");
  b.textContent = "查 「" + text.slice(0, 12) + "」";
  b.dataset.word = text;
  b.classList.remove("hidden");
  const bw = b.offsetWidth, bh = b.offsetHeight, margin = 8;
  let left = rect.left + rect.width / 2 - bw / 2;
  left = Math.max(margin, Math.min(left, window.innerWidth - bw - margin));
  let top = rect.top - bh - margin; // prefer above the selection
  if (top < margin) top = rect.bottom + margin; // flip below on collision
  top = Math.max(margin, Math.min(top, window.innerHeight - bh - margin));
  b.style.left = left + "px";
  b.style.top = top + "px";
}
function selectionRect() {
  const sel = window.getSelection ? window.getSelection() : null;
  if (sel && sel.rangeCount) {
    const r = sel.getRangeAt(0).getBoundingClientRect();
    if (r && (r.width || r.height)) return r;
  }
  return { left: lastMouse.x, top: lastMouse.y, right: lastMouse.x, bottom: lastMouse.y, width: 0, height: 0 };
}
function hideSelBubble() { $("#sel-bubble").classList.add("hidden"); }
$("#sel-bubble").onclick = () => {
  const w = $("#sel-bubble").dataset.word;
  hideSelBubble();
  $("#query").value = w;
  switchTab("search");
  doSearch(w, true, true);
};
document.addEventListener("mouseup", (e) => {
  if (e.target.closest && e.target.closest("#sel-bubble")) return;
  setTimeout(() => {
    const sel = window.getSelection ? String(window.getSelection()) : "";
    const t = TouitsuState.cleanSelection(sel);
    if (t && !/INPUT|TEXTAREA/.test(document.activeElement.tagName)) showSelBubble(t, selectionRect());
    else hideSelBubble();
  }, 0);
});
document.addEventListener("scroll", hideSelBubble, true);
async function clipboardLookup() {
  try {
    const t = TouitsuState.cleanSelection(await navigator.clipboard.readText());
    if (!t) { toast("剪贴板无可查词文本"); return; }
    $("#query").value = t;
    switchTab("search");
    doSearch(t);
  } catch {
    toast("无法读取剪贴板（需授权）");
  }
}
$("#btn-clipboard").onclick = clipboardLookup;

window.addEventListener("message", (e) => {
  const m = e.data || {};
  if (m.type === "entry") {
    $("#query").value = m.word;
    doSearch(m.word);
  } else if (m.type === "audio") {
    playAudio(m.url);
  } else if (m.type === "selection") {
    const t = TouitsuState.cleanSelection(m.text);
    if (t) {
      let rect = m.rect;
      const f = [...document.querySelectorAll("#results iframe, #entry-panel-frame")].find((x) => x.contentWindow === e.source);
      if (f && rect) {
        const fr = f.getBoundingClientRect();
        rect = { left: rect.left + fr.left, top: rect.top + fr.top, right: rect.right + fr.left, bottom: rect.bottom + fr.top, width: rect.width, height: rect.height };
      }
      showSelBubble(t, rect || selectionRect());
    }
  } else if (m.type === "measure") {
    document.querySelectorAll("#results iframe").forEach((f) => {
      if (f.contentWindow === e.source) {
        const cur = parseInt(f.style.height || "0", 10) || 0;
        const r = TouitsuMeasure.nextFrameHeight(m.height, { current: cur, max: 1200, padding: 2, epsilon: 2 });
        if (r.changed) f.style.height = r.height + "px";
        f.style.overflow = r.scroll ? "auto" : "hidden";
      }
    });
  }
});

async function loadDicts() {
  state.dicts = await (await fetch("/api/dictionaries")).json();
  state.tagRegistry = await (await fetch("/api/tags")).json();
  const groups = [...new Set(state.dicts.flatMap((d) => d.groups))];
  const sel = $("#group-select");
  sel.innerHTML = '<option value="">全部分组</option>';
  groups.forEach((g) => {
    const o = document.createElement("option");
    o.value = g;
    o.textContent = g;
    sel.appendChild(o);
  });
  sel.value = state.ui.group;
  renderChips();
  renderSelectedBar();
  renderRecents();
  renderTagMode();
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
      const r = TouitsuTags.applyClick(
        all, state.ui.selectedTags, tag,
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

function renderTagMode() {
  document.querySelectorAll("#tag-mode button").forEach((b) => {
    b.classList.toggle("on", b.dataset.mode === state.ui.tagMode);
  });
}
function renderMatchMode() {
  document.querySelectorAll("#match-mode button").forEach((b) => {
    b.classList.toggle("on", b.dataset.mode === state.ui.matchMode);
  });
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
    b.textContent = w;
    b.title = "点击回跳";
    b.onclick = () => {
      $("#query").value = w;
      switchTab("search");
      doSearch(w);
    };
    bar.appendChild(b);
  });
}

/* ---- empty state: quick tags ---- */
function renderEmptyState() {
  const box = $("#empty-state");
  const q = $("#query").value.trim();
  if (q) {
    box.classList.add("hidden");
    return;
  }
  box.classList.remove("hidden");
  box.innerHTML = "";
  const h2 = document.createElement("div");
  h2.className = "empty-h";
  h2.textContent = "常用标签";
  box.appendChild(h2);
  const row2 = document.createElement("div");
  row2.className = "empty-row";
  allTagIds().slice(0, 8).forEach((tag) => {
    const b = document.createElement("button");
    b.className = "chip";
    const d = applyChipColor(b, tag);
    b.textContent = d.label;
    b.onclick = () => {
      state.ui.selectedTags = TouitsuTags.toggleTag(state.ui.selectedTags, tag);
      saveUI();
      renderChips();
      renderSelectedBar();
      setAdvanced(true);
    };
    row2.appendChild(b);
  });
  box.appendChild(row2);
}

function setAdvanced(open) {
  state.ui.advancedOpen = open;
  saveUI();
  $("#advanced").classList.toggle("hidden", !open);
  $("#btn-advanced").setAttribute("aria-expanded", open ? "true" : "false");
  $("#btn-advanced").classList.toggle("on", open);
}

/* ---- results ---- */
function makeSection(dictName, tags, via, htmls) {
  const sec = document.createElement("div");
  sec.className = "dict-section";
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
  copy.title = "复制释义文本";
  copy.onclick = (e) => {
    e.stopPropagation();
    const doc = iframe.contentDocument;
    const text = doc ? doc.body.innerText : "";
    navigator.clipboard.writeText(text).then(
      () => toast("已复制释义"),
      () => toast("复制失败")
    );
  };
  head.appendChild(copy);
  head.appendChild(arrow);
  head.onclick = () => {
    sec.classList.toggle("collapsed");
    arrow.textContent = sec.classList.contains("collapsed") ? "▶" : "▼";
  };
  const body = document.createElement("div");
  body.className = "dict-body";
  const iframe = document.createElement("iframe");
  iframe.srcdoc = NORMALIZE_CSS + htmls.join("<hr>") + INJECT;
  body.appendChild(iframe);
  sec.appendChild(head);
  sec.appendChild(body);
  return sec;
}

let searchSeq = 0;
async function doSearch(q, record = true, fromSelection = false) {
  if (!q) {
    renderEmptyState();
    return;
  }
  const seq = ++searchSeq;
  $("#suggest").classList.add("hidden");
  $("#empty-state").classList.add("hidden");
  state.ui.recents = TouitsuState.pushRecent(state.ui.recents, q);
  if (record) state.history = TouitsuHistory.push(state.history, q);
  saveUI();
  renderRecents();
  renderBreadcrumb();
  const params = new URLSearchParams({ q });
  if (state.ui.selectedTags.length) {
    params.set("tags", state.ui.selectedTags.join(","));
    params.set("tag_mode", state.ui.tagMode);
  }
  if (state.ui.group) params.set("groups", state.ui.group);
  params.set("mode", state.ui.matchMode);
  params.set("use_deinflect", $("#use-deinflect").checked ? "true" : "false");
  $("#status").textContent = "查询中…";
  let data;
  try {
    data = await (await fetch("/api/lookup?" + params)).json();
  } catch {
    if (seq === searchSeq) $("#status").textContent = "查询失败：服务未响应";
    return;
  }
  if (seq !== searchSeq) return; // a newer search superseded this one
  if (fromSelection && !data.results.length) {
    toast(`未找到「${q}」`);
    return;
  }
  renderResults(data);
  renderPitch(q, seq);
  const dictCount = new Set(data.results.map((r) => r.dict_id)).size;
  const tried = data.tried.length > 1 ? `（尝试：${data.tried.join("、")}）` : "";
  $("#status").textContent = data.results.length
    ? `共 ${data.results.length} 条结果，来自 ${dictCount} 部词典 ${tried}`
    : `未找到「${q}」${tried}`;
  if (!data.results.length) renderNoResult(q);
}

function renderResults(data) {
  $("#results").innerHTML = "";
  if (state.ui.resultView === "graph") {
    renderGraph(data);
    return;
  }
  if (state.ui.resultView === "cluster") {
    TouitsuLibrary.clusterResults(data.results).forEach((cl) => {
      const wrap = document.createElement("div");
      wrap.className = "cluster" + (cl.shared ? " shared" : "");
      const head = document.createElement("div");
      head.className = "cluster-head";
      const k = document.createElement("span");
      k.className = "cluster-key";
      k.textContent = cl.key;
      head.appendChild(k);
      if (cl.shared) {
        const b = document.createElement("span");
        b.className = "cluster-badge";
        b.textContent = `共享词条 · ${cl.items.length} 部`;
        head.appendChild(b);
      }
      wrap.appendChild(head);
      const body = document.createElement("div");
      body.className = "cluster-body";
      cl.items.forEach((r) =>
        body.appendChild(makeSection(r.dict_name, r.tags, r.matched_via, [r.html]))
      );
      wrap.appendChild(body);
      $("#results").appendChild(wrap);
    });
  } else {
    const byDict = new Map();
    data.results.forEach((r) => {
      if (!byDict.has(r.dict_id)) byDict.set(r.dict_id, { ...r, htmls: [] });
      byDict.get(r.dict_id).htmls.push(r.html);
    });
    let idx = 0;
    byDict.forEach((d) => {
      const sec = makeSection(d.dict_name, d.tags, d.matched_via, d.htmls);
      if (idx >= 3) {
        sec.classList.add("collapsed");
        sec.querySelector(".arrow").textContent = "▶";
      }
      $("#results").appendChild(sec);
      idx++;
    });
  }
}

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

function stripHtml(html) {
  const tmp = document.createElement("div");
  tmp.innerHTML = html;
  return (tmp.textContent || "").replace(/\s+/g, " ").trim();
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
  snip.textContent = stripHtml(d.html).slice(0, 60);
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
  f.srcdoc = NORMALIZE_CSS + d.html + INJECT;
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
    mk("切到全文模式", () => {
      state.ui.matchMode = "full";
      saveUI(); renderMatchMode(); doSearch(q, false);
    });
  if (state.ui.group)
    mk("扩大词典范围", () => {
      state.ui.group = "";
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

function renderBreadcrumb() {
  const bar = $("#nav-bar");
  if (!bar) return;
  $("#nav-back").disabled = !TouitsuHistory.canBack(state.history);
  $("#nav-forward").disabled = !TouitsuHistory.canForward(state.history);
  const trail = $("#breadcrumb");
  trail.innerHTML = "";
  state.history.stack.forEach((w, i) => {
    const b = document.createElement("button");
    b.className = "crumb" + (i === state.history.index ? " current" : "");
    b.textContent = w;
    b.onclick = () => {
      state.history = { stack: state.history.stack, index: i };
      $("#query").value = w;
      doSearch(w, false);
    };
    trail.appendChild(b);
    if (i < state.history.stack.length - 1) {
      const sep = document.createElement("span");
      sep.className = "crumb-sep";
      sep.textContent = "›";
      trail.appendChild(sep);
    }
  });
}
function navBack() {
  const r = TouitsuHistory.back(state.history);
  if (!r.word) return;
  state.history = r.hist;
  $("#query").value = r.word;
  doSearch(r.word, false);
}
function navForward() {
  const r = TouitsuHistory.forward(state.history);
  if (!r.word) return;
  state.history = r.hist;
  $("#query").value = r.word;
  doSearch(r.word, false);
}

/* ---- suggest ---- */
let suggestTimer = null;
$("#query").addEventListener("input", () => {
  clearTimeout(suggestTimer);
  const q = $("#query").value.trim();
  if (!q) {
    $("#suggest").classList.add("hidden");
    renderEmptyState();
    return;
  }
  $("#empty-state").classList.add("hidden");
  suggestTimer = setTimeout(async () => {
    const rows = await (await fetch("/api/suggest?q=" + encodeURIComponent(q))).json();
    const box = $("#suggest");
    box.innerHTML = "";
    if (!rows.length) {
      box.classList.add("hidden");
      return;
    }
    rows.forEach((r) => {
      const d = document.createElement("div");
      d.textContent = r.key;
      const src = document.createElement("span");
      src.className = "src";
      src.textContent = r.dict_name;
      d.appendChild(src);
      d.onclick = () => {
        $("#query").value = r.key;
        box.classList.add("hidden");
        doSearch(r.key);
      };
      box.appendChild(d);
    });
    box.classList.remove("hidden");
    idleFetchFrequency(q);
  }, 250);
});
$("#query").addEventListener("keydown", (e) => {
  if (e.key === "Enter") doSearch($("#query").value.trim());
});
document.addEventListener("click", (e) => {
  if (!e.target.closest(".searchbar")) $("#suggest").classList.add("hidden");
});
$("#btn-search").onclick = () => doSearch($("#query").value.trim());
$("#btn-advanced").onclick = () => setAdvanced(!state.ui.advancedOpen);
$("#group-select").onchange = (e) => {
  state.ui.group = e.target.value;
  saveUI();
  rerunIfQuery();
};
$("#tag-all").onclick = () => {
  state.ui.selectedTags = TouitsuTags.selectAll(allTagIds());
  saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery();
};
$("#tag-invert").onclick = () => {
  state.ui.selectedTags = TouitsuTags.invertSelection(allTagIds(), state.ui.selectedTags);
  saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery();
};
$("#tag-clear").onclick = () => {
  state.ui.selectedTags = TouitsuTags.clearSelection();
  saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery();
};
document.querySelectorAll("#tag-mode button").forEach((b) => {
  b.onclick = () => {
    state.ui.tagMode = b.dataset.mode;
    saveUI(); renderTagMode(); rerunIfQuery();
  };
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
  const shelves = TouitsuLibrary.groupDictionaries(filtered, state.tagRegistry, true);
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
      renderManager();
    };
    sec.appendChild(head);
    const body = document.createElement("div");
    body.className = "shelf-body" + (collapsed ? " hidden" : "");
    if (!shelf.dicts.length) {
      const e = document.createElement("div");
      e.className = "shelf-empty";
      e.textContent = "空分类";
      body.appendChild(e);
    }
    shelf.dicts.forEach((d) => body.appendChild(makeDictCard(d)));
    sec.appendChild(body);
    wrap.appendChild(sec);
  });
  updateBatchBar();
}

function makeDictCard(d) {
  const card = document.createElement("div");
  card.className = "dict-card" + (d.enabled ? "" : " disabled");
  card.dataset.id = d.id;
  card.draggable = true;
  card.ondragstart = (e) => {
    e.dataTransfer.setData("text/plain", d.id);
    e.dataTransfer.effectAllowed = "move";
    card.classList.add("dragging");
  };
  card.ondragend = () => card.classList.remove("dragging");
  card.ondragover = (e) => {
    e.preventDefault();
    card.classList.add("drag-over");
  };
  card.ondragleave = () => card.classList.remove("drag-over");
  card.ondrop = (e) => {
    e.preventDefault();
    card.classList.remove("drag-over");
    const dragged = e.dataTransfer.getData("text/plain");
    if (dragged && dragged !== d.id) reorderDrag(dragged, d.id);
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
    sel.checked ? state.libSelection.add(d.id) : state.libSelection.delete(d.id);
    updateBatchBar();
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
  nameWrap.onclick = () => card.querySelector(".card-edit").classList.toggle("hidden");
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
  path.textContent = d.dir;
  path.title = d.mdx_path;
  card.appendChild(path);
  const ed = document.createElement("div");
  ed.className = "card-edit hidden";
  const tagIn = document.createElement("input");
  tagIn.type = "text";
  tagIn.value = (d.tags || []).join(", ");
  tagIn.placeholder = "标签（内部 id，逗号分隔）";
  const gIn = document.createElement("input");
  gIn.type = "text";
  gIn.value = (d.groups || []).join(", ");
  gIn.placeholder = "分组";
  const save = document.createElement("button");
  save.className = "link-btn";
  save.textContent = "保存";
  save.onclick = () =>
    saveDict(d.id, {
      tags: tagIn.value.split(/[,，]/).map((s) => s.trim()).filter(Boolean),
      groups: gIn.value.split(/[,，]/).map((s) => s.trim()).filter(Boolean),
    });
  const up = document.createElement("button");
  up.className = "link-btn";
  up.textContent = "上移";
  up.onclick = () => movePriority(d.id, -1);
  const down = document.createElement("button");
  down.className = "link-btn";
  down.textContent = "下移";
  down.onclick = () => movePriority(d.id, 1);
  ed.append(tagIn, gIn, save, up, down);
  card.appendChild(ed);
  return card;
}

async function reorderDrag(dragged, target) {
  const ordered = [...state.dicts]
    .sort((a, b) => (a.priority || 0) - (b.priority || 0))
    .map((d) => d.id);
  const next = TouitsuLibrary.moveBefore(ordered, dragged, target);
  await fetch("/api/priority", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ordered_ids: next }),
  });
  await loadDicts();
  renderManager();
  toast("已调整优先级");
}

async function movePriority(id, delta) {
  const ordered = [...state.dicts].sort((a, b) => (a.priority || 0) - (b.priority || 0));
  const i = ordered.findIndex((d) => d.id === id);
  const j = i + delta;
  if (i < 0 || j < 0 || j >= ordered.length) return;
  [ordered[i], ordered[j]] = [ordered[j], ordered[i]];
  await fetch("/api/priority", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ordered_ids: ordered.map((d) => d.id) }),
  });
  await loadDicts();
  renderManager();
}

function updateBatchBar() {
  const n = state.libSelection.size;
  $("#batch-enable").disabled = n === 0;
  $("#batch-disable").disabled = n === 0;
  $("#batch-count").textContent = n ? `已选 ${n} 部` : "";
}
async function batchSet(enabled) {
  const ids = [...state.libSelection];
  await fetch("/api/dictionaries/batch", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ids, enabled }),
  });
  state.libSelection.clear();
  await loadDicts();
  renderManager();
  toast(enabled ? "已启用所选" : "已禁用所选");
}

async function saveDict(id, body) {
  await fetch("/api/dictionaries/" + id, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  toast("已保存");
  await loadDicts();
  renderManager();
}

/* ---- hot-add modal (single entry) ---- */
function openAddModal() {
  $("#add-modal").classList.remove("hidden");
  $("#add-path").focus();
}
function closeAddModal() {
  $("#add-modal").classList.add("hidden");
  state.addPreview = null;
  $("#add-preview").innerHTML = "";
  $("#add-error").classList.add("hidden");
  $("#add-import").disabled = true;
}
async function scanAdd() {
  const path = $("#add-path").value.trim();
  if (!path) return;
  $("#add-error").classList.add("hidden");
  $("#add-preview").textContent = "扫描中…";
  const r = await fetch("/api/scan", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ path }),
  });
  if (!r.ok) {
    const e = await r.json();
    $("#add-error").textContent = e.detail || "扫描失败";
    $("#add-error").classList.remove("hidden");
    $("#add-preview").innerHTML = "";
    $("#add-import").disabled = true;
    return;
  }
  state.addPreview = (await r.json()).items;
  renderAddPreview();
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
    row.appendChild(cb);
    const nm = document.createElement("span");
    nm.className = "name";
    nm.textContent = item.name;
    row.appendChild(nm);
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
      badge.textContent = item.conflict === "duplicate" ? "重复" : "重名";
      row.appendChild(badge);
    }
    box.appendChild(row);
  });
  $("#add-import").disabled = state.addPreview.length === 0;
}
async function importAdd() {
  const boxes = [...document.querySelectorAll("#add-preview input[type=checkbox]")];
  const items = boxes.filter((b) => b.checked).map((b) => state.addPreview[+b.dataset.idx]);
  if (!items.length) {
    toast("未选择词典");
    return;
  }
  const r = await fetch("/api/import", {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ items, conflict: $("#add-conflict").value }),
  });
  const res = await r.json();
  closeAddModal();
  await loadDicts();
  renderManager();
  toast(`导入 ${res.imported} 部，跳过 ${res.skipped}，覆盖 ${res.overwritten}`);
  (res.ids || []).forEach((id) => {
    const c = document.querySelector(`.dict-card[data-id="${id}"]`);
    if (c) {
      c.classList.add("hot-added");
      setTimeout(() => c.classList.remove("hot-added"), 1600);
    }
  });
}

$("#btn-add-dict").onclick = openAddModal;
$("#add-close").onclick = closeAddModal;
$("#add-scan").onclick = scanAdd;
$("#add-import").onclick = importAdd;
$("#add-path").addEventListener("keydown", (e) => {
  if (e.key === "Enter") scanAdd();
});
$("#lib-filter").oninput = (e) => {
  state.libFilter = e.target.value;
  renderManager();
};
$("#batch-enable").onclick = () => batchSet(true);
$("#batch-disable").onclick = () => batchSet(false);

$("#tab-search").onclick = () => switchTab("search");
$("#tab-manage").onclick = () => switchTab("manage");
$("#tab-repair").onclick = () => switchTab("repair");
function switchTab(name) {
  ["search", "manage", "repair"].forEach((t) => {
    $("#tab-" + t).classList.toggle("active", name === t);
    $("#view-" + t).classList.toggle("hidden", name !== t);
  });
  if (name === "manage") renderManager();
  if (name === "repair") renderRepairDicts();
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
$("#btn-diagnose").onclick = async () => {
  const id = $("#repair-dict").value;
  if (!id) return;
  $("#repair-findings").textContent = "诊断中…";
  $("#repair-result").innerHTML = "";
  const r = await fetch("/api/repair/diagnose/" + id);
  renderFindings(await r.json());
};
$("#btn-repair").onclick = async () => {
  const id = $("#repair-dict").value;
  const ops = [...document.querySelectorAll(".repair-op:checked")].map((c) => c.value);
  if (!id || !ops.length) { toast("请选择词典与修复算子"); return; }
  $("#repair-result").textContent = "修复打包中…";
  const r = await fetch("/api/repair/" + id, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify({ ops }),
  });
  if (!r.ok) { $("#repair-result").textContent = (await r.json()).detail || "修复失败"; return; }
  const res = await r.json();
  const box = $("#repair-result");
  box.innerHTML = "";
  const h = document.createElement("div");
  h.className = "empty-h";
  h.textContent = `修复完成：词条 ${res.entries_before} → ${res.entries_after}`;
  box.appendChild(h);
  const cmp = document.createElement("div");
  cmp.className = "repair-cmp";
  res.after.findings.forEach((f) => {
    const before = res.before.findings.find((b) => b.id === f.id);
    const row = document.createElement("div");
    row.className = "finding";
    row.textContent = `${f.label}：${before ? before.count : "?"} → ${f.count}`;
    cmp.appendChild(row);
  });
  box.appendChild(cmp);
  const out = document.createElement("div");
  out.className = "card-path";
  out.textContent = "输出：" + res.output_path;
  box.appendChild(out);
  toast("修复完成，已生成新 mdx");
};

$("#btn-theme").onclick = () => {
  state.ui.theme = state.ui.theme === "dark" ? "light" : "dark";
  saveUI();
  applyTheme();
};
$("#nav-back").onclick = navBack;
$("#nav-forward").onclick = navForward;
function renderResultView() {
  document.querySelectorAll("#result-view button").forEach((b) => {
    b.classList.toggle("on", b.dataset.view === state.ui.resultView);
  });
}
document.querySelectorAll("#result-view button").forEach((b) => {
  b.onclick = () => {
    state.ui.resultView = b.dataset.view;
    saveUI();
    renderResultView();
    rerunIfQuery();
  };
});
document.addEventListener("keydown", (e) => {
  const inField = /INPUT|TEXTAREA|SELECT/.test(document.activeElement.tagName);
  if (e.key === "Escape") { closeEntryPanel(); }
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
  }
});

/* ---- command palette (Ctrl+K) ---- */
const COMMANDS = [
  { id: "search", label: "聚焦搜索框", keywords: "search focus 搜索", run: () => { switchTab("search"); $("#query").focus(); } },
  { id: "clipboard", label: "剪贴板查词", keywords: "clipboard paste 剪贴板", run: clipboardLookup },
  { id: "library", label: "打开词典库", keywords: "library 词典库", run: () => switchTab("manage") },
  { id: "repair", label: "打开修复词典", keywords: "repair 修复 修复词典", run: () => switchTab("repair") },
  { id: "add", label: "添加词典", keywords: "add import 添加", run: () => { switchTab("manage"); openAddModal(); } },
  { id: "theme", label: "切换深色/浅色", keywords: "dark theme 深色", run: () => $("#btn-theme").click() },
  { id: "clear-tags", label: "清空标签", keywords: "clear tags 清空", run: () => { state.ui.selectedTags = []; saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery(); } },
  { id: "all-tags", label: "全选标签", keywords: "all tags 全选", run: () => { state.ui.selectedTags = TouitsuTags.selectAll(allTagIds()); saveUI(); renderChips(); renderSelectedBar(); rerunIfQuery(); } },
  { id: "reset-mode", label: "重置匹配模式", keywords: "reset mode 重置", run: () => { state.ui.matchMode = "full"; saveUI(); renderMatchMode(); rerunIfQuery(); } },
  { id: "cluster", label: "结果并置视图", keywords: "cluster 并置", run: () => { state.ui.resultView = "cluster"; saveUI(); renderResultView(); rerunIfQuery(); } },
  { id: "list", label: "结果列表视图", keywords: "list 列表", run: () => { state.ui.resultView = "list"; saveUI(); renderResultView(); rerunIfQuery(); } },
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
  else if (e.key === "Escape") { closePalette(); }
});
$("#palette").onclick = (e) => { if (e.target.id === "palette") closePalette(); };

applyTheme();
renderResultView();
setAdvanced(state.ui.advancedOpen);
loadDicts();
loadConfig();

$("#pair-submit").onclick = () => {
  const tok = $("#pair-token").value.trim();
  if (!tok) return;
  localStorage.setItem("touitsu.token", tok);
  state.readOnly = false;
  document.body.classList.remove("readonly");
  renderPairBanner();
  toast("已配对，写操作已解锁");
};
$("#freq-enabled").onchange = async (e) => {
  try {
    await fetch("/api/config/setting", {
      method: "POST",
      headers: { "Content-Type": "application/json" },
      body: JSON.stringify({ key: "ranking.frequency.enabled", value: e.target.checked }),
    });
    state.config.ranking.frequency.enabled = e.target.checked;
    toast(e.target.checked ? "词频参考已开启（异步）" : "词频参考已关闭");
  } catch {
    e.target.checked = !e.target.checked;
  }
};