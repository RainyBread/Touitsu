const state = {
  dicts: [],
  tagRegistry: {},
  ui: loadUI(),
  anchor: null,
};
const $ = (sel) => document.querySelector(sel);

function loadUI() {
  try {
    return TouitsuState.normalizeState(JSON.parse(localStorage.getItem("touitsu.ui.v1") || "null"));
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
  if (q) doSearch(q);
}

const INJECT = `<script>
(function () {
  function post(m) { parent.postMessage(m, '*'); }
  function measure() {
    var de = document.documentElement, b = document.body;
    if (de) de.style.height = 'auto';
    if (b) b.style.height = 'auto';
    var h = b ? b.scrollHeight : (de ? de.scrollHeight : 0);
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
  if (document.readyState === 'complete') measure();
  else window.addEventListener('load', measure);
  if (window.ResizeObserver && document.body) {
    new ResizeObserver(function () { measure(); }).observe(document.body);
  }
  setTimeout(measure, 300);
  setTimeout(measure, 1200);
})();
<\/script>`;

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

window.addEventListener("message", (e) => {
  const m = e.data || {};
  if (m.type === "entry") {
    $("#query").value = m.word;
    doSearch(m.word);
  } else if (m.type === "audio") {
    playAudio(m.url);
  } else if (m.type === "measure") {
    document.querySelectorAll("#results iframe").forEach((f) => {
      if (f.contentWindow === e.source) {
        const cur = parseInt(f.style.height || "0", 10) || 0;
        const r = TouitsuMeasure.nextFrameHeight(m.height, { current: cur, max: 1200, padding: 0, epsilon: 2 });
        if (r.changed) f.style.height = r.height + "px";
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

/* ---- empty state: recents + quick tags ---- */
function renderEmptyState() {
  const box = $("#empty-state");
  const q = $("#query").value.trim();
  if (q) {
    box.classList.add("hidden");
    return;
  }
  box.classList.remove("hidden");
  box.innerHTML = "";
  if (state.ui.recents.length) {
    const h = document.createElement("div");
    h.className = "empty-h";
    h.textContent = "最近查询";
    box.appendChild(h);
    const row = document.createElement("div");
    row.className = "empty-row";
    state.ui.recents.forEach((w) => {
      const b = document.createElement("button");
      b.className = "chip";
      b.textContent = w;
      b.onclick = () => {
        $("#query").value = w;
        doSearch(w);
      };
      row.appendChild(b);
    });
    box.appendChild(row);
  }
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
  head.appendChild(arrow);
  head.onclick = () => {
    sec.classList.toggle("collapsed");
    arrow.textContent = sec.classList.contains("collapsed") ? "▶" : "▼";
  };
  const body = document.createElement("div");
  body.className = "dict-body";
  const iframe = document.createElement("iframe");
  iframe.srcdoc = htmls.join("<hr>") + INJECT;
  body.appendChild(iframe);
  sec.appendChild(head);
  sec.appendChild(body);
  return sec;
}

let searchSeq = 0;
async function doSearch(q) {
  if (!q) {
    renderEmptyState();
    return;
  }
  const seq = ++searchSeq;
  $("#suggest").classList.add("hidden");
  $("#empty-state").classList.add("hidden");
  state.ui.recents = TouitsuState.pushRecent(state.ui.recents, q);
  saveUI();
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
  $("#results").innerHTML = "";
  const byDict = new Map();
  data.results.forEach((r) => {
    if (!byDict.has(r.dict_id)) byDict.set(r.dict_id, { ...r, htmls: [] });
    byDict.get(r.dict_id).htmls.push(r.html);
  });
  byDict.forEach((d) =>
    $("#results").appendChild(makeSection(d.dict_name, d.tags, d.matched_via, d.htmls))
  );
  const tried = data.tried.length > 1 ? `（尝试：${data.tried.join("、")}）` : "";
  $("#status").textContent = data.results.length
    ? `共 ${data.results.length} 条结果，来自 ${byDict.size} 部词典 ${tried}`
    : `未找到「${q}」${tried}`;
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

/* ---- dictionary manager (redesigned in P5) ---- */
function renderManager() {
  const tbody = $("#dict-table tbody");
  tbody.innerHTML = "";
  state.dicts.forEach((d) => {
    const tr = document.createElement("tr");
    const tdOn = document.createElement("td");
    const cb = document.createElement("input");
    cb.type = "checkbox";
    cb.checked = d.enabled;
    cb.onchange = () => saveDict(d.id, { enabled: cb.checked });
    tdOn.appendChild(cb);
    const tdName = document.createElement("td");
    tdName.textContent = d.name;
    const tdTags = document.createElement("td");
    const tagIn = document.createElement("input");
    tagIn.type = "text";
    tagIn.value = d.tags.join(", ");
    tagIn.onchange = () =>
      saveDict(d.id, { tags: tagIn.value.split(/[,，]/).map((s) => s.trim()).filter(Boolean) });
    tdTags.appendChild(tagIn);
    const tdGroups = document.createElement("td");
    const gIn = document.createElement("input");
    gIn.type = "text";
    gIn.value = d.groups.join(", ");
    gIn.onchange = () =>
      saveDict(d.id, { groups: gIn.value.split(/[,，]/).map((s) => s.trim()).filter(Boolean) });
    tdGroups.appendChild(gIn);
    const tdRes = document.createElement("td");
    tdRes.className = "res-badge";
    tdRes.textContent = [d.mdd_path ? "mdd" : "", d.css_path ? "css" : ""].filter(Boolean).join(" + ") || "—";
    tr.append(tdOn, tdName, tdTags, tdGroups, tdRes);
    tbody.appendChild(tr);
  });
}
async function saveDict(id, body) {
  await fetch("/api/dictionaries/" + id, {
    method: "POST",
    headers: { "Content-Type": "application/json" },
    body: JSON.stringify(body),
  });
  toast("已保存");
  await loadDicts();
}
$("#btn-rescan").onclick = async () => {
  await fetch("/api/rescan", { method: "POST" });
  await loadDicts();
  renderManager();
  toast("扫描完成");
};

$("#tab-search").onclick = () => switchTab("search");
$("#tab-manage").onclick = () => switchTab("manage");
function switchTab(name) {
  $("#tab-search").classList.toggle("active", name === "search");
  $("#tab-manage").classList.toggle("active", name === "manage");
  $("#view-search").classList.toggle("hidden", name !== "search");
  $("#view-manage").classList.toggle("hidden", name !== "manage");
  if (name === "manage") renderManager();
}

setAdvanced(state.ui.advancedOpen);
loadDicts();