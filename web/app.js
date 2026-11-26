const state = { tags: new Set(), group: "", dicts: [], tagRegistry: {} };
const $ = (sel) => document.querySelector(sel);

function applyChipColor(el, internal) {
  const d = TouitsuTags.displayTag(internal, state.tagRegistry);
  el.style.setProperty("--chip-color", d.color);
  el.style.setProperty("--chip-bg", d.bg);
  return d;
}

const INJECT = `<script>
(function () {
  function post(m) { parent.postMessage(m, '*'); }
  function measure() {
    // Force content-driven height so scrollHeight does not track the frame's
    // own height (dictionary CSS often sets html,body{height:100%}, which
    // caused an unbounded resize -> measure -> resize feedback loop).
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
        const r = TouitsuMeasure.nextFrameHeight(m.height, {
          current: cur,
          max: 1200,
          padding: 0,
          epsilon: 2,
        });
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
  renderChips();
}

function renderChips() {
  const box = $("#tag-chips");
  box.innerHTML = "";
  TouitsuTags.sortedTags(state.tagRegistry).forEach((tag) => {
    const c = document.createElement("button");
    c.className = "chip" + (state.tags.has(tag) ? " on" : "");
    const d = applyChipColor(c, tag);
    c.textContent = d.label;
    c.onclick = () => {
      state.tags.has(tag) ? state.tags.delete(tag) : state.tags.add(tag);
      renderChips();
      if ($("#query").value.trim()) doSearch($("#query").value.trim());
    };
    box.appendChild(c);
  });
}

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

async function doSearch(q) {
  if (!q) return;
  $("#suggest").classList.add("hidden");
  const params = new URLSearchParams({ q });
  if (state.tags.size) params.set("tags", [...state.tags].join(","));
  if (state.group) params.set("groups", state.group);
  params.set("use_deinflect", $("#use-deinflect").checked ? "true" : "false");
  $("#status").textContent = "查询中…";
  $("#results").innerHTML = "";
  let data;
  try {
    data = await (await fetch("/api/lookup?" + params)).json();
  } catch {
    $("#status").textContent = "查询失败：服务未响应";
    return;
  }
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

let suggestTimer = null;
$("#query").addEventListener("input", () => {
  clearTimeout(suggestTimer);
  const q = $("#query").value.trim();
  if (!q) {
    $("#suggest").classList.add("hidden");
    return;
  }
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
$("#group-select").onchange = (e) => {
  state.group = e.target.value;
  if ($("#query").value.trim()) doSearch($("#query").value.trim());
};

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
    tdRes.textContent = [d.mdd_path ? "mdd" : "", d.css_path ? "css" : ""]
      .filter(Boolean)
      .join(" + ") || "—";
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

loadDicts();