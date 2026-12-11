/* Frame document builder: sandbox/CSP/nonce/sanitize + bridge script.
 * UMD: window.TouitsuFrame + CommonJS. Pure string logic so it can be
 * unit-tested in node without a browser.
 *
 * Two complete security policies:
 *  - strict (default): dictionary scripts are stripped; only the bridge
 *    script runs, via a CSP nonce.
 *  - compat (explicit opt-in): dictionary inline/external scripts are kept;
 *    `unsafe-inline` is used and no nonce is emitted (a nonce would make
 *    `unsafe-inline` ineffective in CSP3).
 */
(function (root, factory) {
  if (typeof module === "object" && module.exports) module.exports = factory();
  else root.TouitsuFrame = factory();
})(typeof self !== "undefined" ? self : this, function () {
  "use strict";

  var NORMALIZE_CSS = [
    "html{color-scheme:light}",
    "img,svg,video,canvas{max-width:100%;height:auto}",
    "audio{max-width:100%;width:280px;height:32px}",
    "table{max-width:100%}",
    "body{overflow-wrap:break-word}"
  ].join("\n");

  function escapeAttr(text) {
    return String(text == null ? "" : text)
      .replace(/&/g, "&amp;")
      .replace(/"/g, "&quot;")
      .replace(/</g, "&lt;")
      .replace(/>/g, "&gt;");
  }

  function stripDocumentWrappers(html) {
    return String(html || "")
      .replace(/<!doctype[^>]*>/gi, "")
      .replace(/<\/?html\b[^>]*>/gi, "")
      .replace(/<\/?head\b[^>]*>/gi, "")
      .replace(/<\/?body\b[^>]*>/gi, "");
  }

  /* Remove complete elements first; if an opening tag is still present the
   * dictionary left it unclosed, so the browser would render the rest as
   * script/style text. Dropping that tail keeps function declarations and CSS
   * out of the visible entry and out of the copy buffer. */
  function stripElement(out, tag) {
    out = out.replace(
      new RegExp("<" + tag + "\\b[^>]*>[\\s\\S]*?<\\/" + tag + "\\s*>", "gi"),
      ""
    );
    out = out.replace(new RegExp("<" + tag + "\\b[^>]*\\/\\s*>", "gi"), "");
    var open = out.search(new RegExp("<" + tag + "\\b", "i"));
    return open >= 0 ? out.slice(0, open) : out;
  }

  /* Keep complete <style> blocks (they are the dictionary's actual styling),
   * but an unclosed one must not swallow the rest of the entry as CSS text. */
  function stripUnclosedStyleTail(out) {
    var lower = out.toLowerCase();
    var close = lower.lastIndexOf("</style");
    var open = lower.lastIndexOf("<style");
    return open > close ? out.slice(0, open) : out;
  }

  /* Strict mode sanitization. This is intentionally regex-based (dictionary
   * HTML is parsed by the browser, not by us) and is defense-in-depth on top
   * of the iframe sandbox + CSP. It removes executable vectors without
   * touching normal markup/text. */
  function sanitizeStrict(html) {
    var out = stripDocumentWrappers(html);
    out = stripElement(out, "script");
    out = stripUnclosedStyleTail(out);
    out = out.replace(/<title\b[^>]*>[\s\S]*?<\/title\s*>/gi, "");
    out = out.replace(/<meta\b[^>]*\/?\s*>/gi, "");
    out = out.replace(/<iframe\b[^>]*>[\s\S]*?<\/iframe\s*>/gi, "");
    out = out.replace(/<(iframe|object|embed)\b[^>]*\/?\s*>/gi, "");
    out = out.replace(/\son[a-z0-9_-]+\s*=\s*(?:"[^"]*"|'[^']*'|[^\s>]+)/gi, "");
    out = out.replace(/(href|src|action)\s*=\s*(["'])\s*javascript:[^"']*\2/gi, "$1=$2#$2");
    out = out.replace(/(href|src|action)\s*=\s*javascript:[^\s>]+/gi, '$1="#"');
    return out;
  }

  function resourceSources(origin, allowExternal) {
    var srcs = [origin || "'none'", "data:", "blob:"];
    if (allowExternal) srcs.push("https:");
    return srcs.join(" ");
  }

  function buildCsp(opts) {
    opts = opts || {};
    var origin = opts.origin || "";
    var strict = opts.strict !== false;
    var allowExternal = !!opts.allowExternal;
    var nonce = opts.nonce || "";
    var script = strict
      ? "'nonce-" + nonce + "'"
      : "'unsafe-inline' " + (origin || "") + (allowExternal ? " https:" : "");
    var connect = strict
      ? "'none'"
      : (origin || "'none'") + (allowExternal ? " https:" : "");
    var srcs = resourceSources(origin, allowExternal);
    return [
      "default-src 'none'",
      "script-src " + script.trim(),
      "style-src 'unsafe-inline' " + srcs,
      "img-src " + srcs,
      "media-src " + srcs,
      "font-src " + srcs,
      "connect-src " + connect,
      "frame-src 'none'",
      "object-src 'none'",
      "base-uri 'none'",
      "form-action 'none'"
    ].join("; ");
  }

  /* Bridge script: the ONLY script we inject. It measures height, forwards
   * entry/audio/selection messages, and handles copy requests asynchronously
   * (the parent cannot access contentDocument in an opaque sandbox). */
  function bridgeScript(nonce) {
    var nonceAttr = nonce ? ' nonce="' + escapeAttr(nonce) + '"' : "";
    return "<script" + nonceAttr + ">\n" + [
      "(function(){",
      "function post(m){try{parent.postMessage(m,'*')}catch(e){}}",
      "function measure(){",
      "var de=document.documentElement,b=document.body;",
      "if(de)de.style.height='auto';if(b)b.style.height='auto';",
      "var h=de?de.scrollHeight:0;if(b&&b.scrollHeight>h)h=b.scrollHeight;",
      "post({type:'measure',height:h});",
      "}",
      "function copyText(){",
      "var body=document.body;if(!body)return '';",
      "var clone=body.cloneNode(true);",
      "var blocked=clone.querySelectorAll?clone.querySelectorAll('script,style,noscript,template'):[];",
      "for(var i=0;i<blocked.length;i++){if(blocked[i].parentNode)blocked[i].parentNode.removeChild(blocked[i]);}",
      "var host=document.createElement('div');",
      "host.style.cssText='position:fixed;left:-10000px;top:0;width:800px;visibility:visible;pointer-events:none;';",
      "host.appendChild(clone);document.documentElement.appendChild(host);",
      "var text=host.innerText||host.textContent||'';",
      "if(host.parentNode)host.parentNode.removeChild(host);",
      "return text.replace(/\\r\\n?/g,'\\n').replace(/[ \\t]+\\n/g,'\\n').replace(/\\n{3,}/g,'\\n\\n').trim();",
      "}",
      "var lastVisible='';",
      "function reportVisible(){",
      "var els=document.querySelectorAll('[data-key]'),best=null,bestTop=-1e9;",
      "for(var i=0;i<els.length;i++){var r=els[i].getBoundingClientRect();if(r.bottom>0&&r.top<window.innerHeight&&r.top>bestTop){best=els[i];bestTop=r.top;}}",
      "var key=best?best.getAttribute('data-key'):'';",
      "if(key&&key!==lastVisible){lastVisible=key;post({type:'visible-entry',key:key});}",
      "}",
      "var visibleTimer=0;",
      "window.addEventListener('scroll',function(){if(visibleTimer)return;visibleTimer=setTimeout(function(){visibleTimer=0;reportVisible()},80)},{passive:true});",
      "document.addEventListener('click',function(e){",
      "var a=e.target&&e.target.closest?e.target.closest('a'):null;if(!a)return;",
      "var entry=a.getAttribute('data-entry');",
      "if(entry){e.preventDefault();post({type:'entry',word:entry});return;}",
      "var href=a.getAttribute('href')||'';",
      "if(href.indexOf('/api/resource/')===0&&/\\.(mp3|wav|ogg|m4a|spx|aac|opus|flac)(\\?|$)/i.test(href)){",
      "e.preventDefault();post({type:'audio',url:href});",
      "}",
      "});",
      "var selTimer=0,lastSelText='';",
      "function reportSelection(force){",
      "var sel=window.getSelection?window.getSelection():null;",
      "var text=sel?String(sel):'';",
      "if(!text||!text.trim()){lastSelText='';return;}",
      "if(!force&&text===lastSelText)return;",
      "lastSelText=text;",
      "var r=sel.rangeCount?sel.getRangeAt(0).getBoundingClientRect():null;",
      "post({type:'selection',text:text,rect:r?{left:r.left,top:r.top,right:r.right,bottom:r.bottom,width:r.width,height:r.height}:null});",
      "}",
      "function queueSelection(){if(selTimer)clearTimeout(selTimer);selTimer=setTimeout(function(){selTimer=0;reportSelection(false)},160);}",
      "document.addEventListener('mouseup',function(){setTimeout(function(){reportSelection(false)},0)});",
      "document.addEventListener('selectionchange',queueSelection);",
      // Touch long-press often ends without a mouseup; selectionchange plus
      // touchend is the only reliable path in mobile in-app browsers.
      "document.addEventListener('touchend',function(){setTimeout(function(){reportSelection(true)},50)},{passive:true});",
      "window.addEventListener('message',function(e){",
      "var d=e.data||{};",
      "if(d.type==='copy-request'){",
      "post({type:'copy-result',id:d.id,text:copyText()});",
      "}else if(d.type==='scroll-entry'){",
      "var el=d.id?document.getElementById(d.id):null;",
      "if(el){",
      "var r=el.getBoundingClientRect();",
      // Scroll only this iframe. Element.scrollIntoView() can also scroll the
      // parent page, which used to land the selected word above the sticky
      // console.
      "window.scrollTo({top:Math.max(0,r.top+(window.pageYOffset||0)-4),left:0,behavior:'instant'});",
      "}",
      "}else if(d.type==='remeasure'){measure();}",
      "});",
      "if(document.readyState==='complete'){measure();reportVisible();}else window.addEventListener('load',function(){measure();reportVisible();});",
      "if(window.ResizeObserver&&document.body){new ResizeObserver(function(){measure()}).observe(document.body);}",
      "setTimeout(measure,300);setTimeout(measure,1200);setTimeout(reportVisible,350);",
      "})();",
      "<" + "/script>"
    ].join("\n");
  }

  function buildFrameDocument(opts) {
    opts = opts || {};
    var strict = opts.strict !== false;
    var html = strict ? sanitizeStrict(opts.html) : stripDocumentWrappers(opts.html);
    var nonce = opts.nonce || "";
    var csp = buildCsp({
      origin: opts.origin,
      strict: strict,
      allowExternal: !!opts.allowExternal,
      nonce: nonce
    });
    var head = [
      '<meta charset="utf-8">',
      '<meta http-equiv="Content-Security-Policy" content="' + escapeAttr(csp) + '">',
      '<meta name="referrer" content="no-referrer">',
      '<style>' + NORMALIZE_CSS + '</style>'
    ].join("");
    var lang = opts.lang || "ja";
    // The bridge lives in <head>, before any dictionary markup. Putting it at
    // the end of <body> lets an unclosed <textarea>/<style> in a malformed
    // entry swallow the script as visible text; that text was then copied as
    // "function ..." instead of the entry.
    return "<!doctype html><html lang=\"" + escapeAttr(lang) + "\"><head>" + head +
      bridgeScript(strict ? nonce : "") + "</head><body>" + html + "</body></html>";
  }

  function makeNonce(cryptoObj) {
    var c = cryptoObj || (typeof crypto !== "undefined" ? crypto : null);
    if (c && c.getRandomValues) {
      var a = new Uint8Array(16);
      c.getRandomValues(a);
      return Array.prototype.map.call(a, function (x) {
        return ("0" + x.toString(16)).slice(-2);
      }).join("");
    }
    return String(Date.now()) + Math.random().toString(16).slice(2);
  }

  return {
    NORMALIZE_CSS: NORMALIZE_CSS,
    sanitizeStrict: sanitizeStrict,
    buildCsp: buildCsp,
    buildFrameDocument: buildFrameDocument,
    makeNonce: makeNonce
  };
});
