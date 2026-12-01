/* Session-only lookup trail (pure). UMD: window.TouitsuTrail.
 * A tree of lookups for the breadcrumb popover: each recorded lookup
 * becomes a node under the node that was current when it started. The
 * trail is never persisted; a new browser session starts empty. */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuTrail = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var CAP = 200;

  function empty() {
    return { nodes: [], currentId: null, seq: 0 };
  }

  function current(t) {
    if (!t || !t.currentId) return null;
    for (var i = t.nodes.length - 1; i >= 0; i--) {
      if (t.nodes[i].id === t.currentId) return t.nodes[i];
    }
    return null;
  }

  function push(t, opts) {
    var word = (opts && opts.word || "").trim();
    if (!word) return t;
    var cur = current(t);
    if (cur && cur.word === word) return t;
    var seq = (t.seq || 0) + 1;
    var node = {
      id: "t" + seq,
      word: word,
      parentId: cur ? cur.id : null,
      source: (opts.source || "").trim(),
      kind: opts.kind || "lookup",
    };
    var nodes = t.nodes.concat([node]);
    if (nodes.length > CAP) nodes = nodes.slice(nodes.length - CAP);
    return { nodes: nodes, currentId: node.id, seq: seq };
  }

  /* Append a continuous-lookup batch as parallel children of parentId (the
   * node that was current when the batch started). Unlike push(), the batch
   * does not chain the words; the current pointer parks on the first word.
   * Returns the new trail plus the node ids so the app can map history
   * positions back to exact nodes even when words repeat. */
  function pushBatch(t, opts) {
    opts = opts || {};
    var words = [];
    (opts.words || []).forEach(function (w) {
      w = typeof w === "string" ? w.trim() : "";
      if (w) words.push(w);
    });
    if (!words.length) return { trail: t, ids: [] };
    var parentId = opts.parentId === undefined ? t.currentId : opts.parentId;
    var source = (opts.source || "").trim();
    var batchId = opts.batchId || "";
    var seq = t.seq || 0;
    var nodes = t.nodes.slice();
    var ids = [];
    words.forEach(function (word) {
      seq += 1;
      var id = "t" + seq;
      ids.push(id);
      nodes.push({
        id: id,
        word: word,
        parentId: parentId || null,
        source: source,
        kind: "batch",
        batchId: batchId,
      });
    });
    if (nodes.length > CAP) nodes = nodes.slice(nodes.length - CAP);
    return {
      trail: { nodes: nodes, currentId: ids[0], seq: seq },
      ids: ids,
    };
  }

  /* Moves the current pointer without recording a new lookup (back/forward,
   * breadcrumb or a trail jump). Picks the latest node for that word. */
  function focus(t, word) {
    word = (word || "").trim();
    if (!word) return t;
    for (var i = t.nodes.length - 1; i >= 0; i--) {
      if (t.nodes[i].word === word) {
        return { nodes: t.nodes, currentId: t.nodes[i].id, seq: t.seq };
      }
    }
    return t;
  }

  /* Exact-node focus for a clicked trail row (avoids duplicate-word drift). */
  function focusId(t, id) {
    for (var i = 0; i < t.nodes.length; i++) {
      if (t.nodes[i].id === id) {
        return { nodes: t.nodes, currentId: id, seq: t.seq };
      }
    }
    return t;
  }

  function depth(t, node) {
    var d = 0;
    var parentId = node && node.parentId;
    var guard = 0;
    while (parentId && guard++ < CAP) {
      var parent = null;
      for (var i = 0; i < t.nodes.length; i++) {
        if (t.nodes[i].id === parentId) { parent = t.nodes[i]; break; }
      }
      if (!parent) break;
      d += 1;
      parentId = parent.parentId;
    }
    return d;
  }

  /* Depth-first order: each branch stays together under its parent, so the
   * indented popover follows the tree rather than raw insertion order. */
  function ordered(t) {
    var nodes = (t && t.nodes) || [];
    var byParent = {};
    nodes.forEach(function (node) {
      var key = node.parentId || "";
      (byParent[key] = byParent[key] || []).push(node);
    });
    var out = [], seen = {};
    function walk(parentId, d) {
      (byParent[parentId || ""] || []).forEach(function (node) {
        if (seen[node.id]) return;
        seen[node.id] = true;
        out.push({
          id: node.id, word: node.word, parentId: node.parentId,
          source: node.source, kind: node.kind, batchId: node.batchId,
          depth: d,
        });
        walk(node.id, d + 1);
      });
    }
    walk("", 0);
    // Orphans left by the session cap become roots of their own subtree.
    nodes.forEach(function (node) {
      if (seen[node.id]) return;
      seen[node.id] = true;
      out.push({
        id: node.id, word: node.word, parentId: node.parentId,
        source: node.source, kind: node.kind, batchId: node.batchId,
        depth: 0,
      });
      walk(node.id, 1);
    });
    return out;
  }

  return {
    CAP: CAP,
    empty: empty,
    current: current,
    push: push,
    pushBatch: pushBatch,
    focus: focus,
    focusId: focusId,
    depth: depth,
    ordered: ordered,
  };
});
