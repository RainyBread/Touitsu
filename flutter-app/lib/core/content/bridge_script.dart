import 'sanitizer.dart';

String buildCsp({
  required String origin,
  required bool strict,
  required bool allowExternal,
  required String nonce,
}) {
  final sources = <String>[
    if (origin.isNotEmpty) origin,
    'data:',
    'blob:',
    if (allowExternal) 'https:',
  ].join(' ');
  final script = strict
      ? "'nonce-$nonce'"
      : "'unsafe-inline' $origin${allowExternal ? ' https:' : ''}";
  final connect = strict
      ? "'none'"
      : '$origin${allowExternal ? ' https:' : ''}';
  return [
    "default-src 'none'",
    'script-src ${script.trim()}',
    'style-src \'unsafe-inline\' ${sources.isEmpty ? "'none'" : sources}',
    'img-src ${sources.isEmpty ? "'none'" : sources}',
    'media-src ${sources.isEmpty ? "'none'" : sources}',
    'font-src ${sources.isEmpty ? "'none'" : sources}',
    'connect-src $connect',
    "frame-src 'none'",
    "object-src 'none'",
    "base-uri 'none'",
    "form-action 'none'",
  ].join('; ');
}

String buildBridgeScript({required String nonce}) {
  final nonceAttr = nonce.isEmpty ? '' : ' nonce="${escapeAttr(nonce)}"';
  return '<script$nonceAttr>\n'
      '${_bridgeJs()}\n'
      '</'
      'script>';
}

String buildFrameDocument({
  required String html,
  required String origin,
  required String nonce,
  required bool strict,
  required bool allowExternal,
}) {
  final safeHtml = strict ? sanitizeStrict(html) : sanitizeCompat(html);
  final csp = buildCsp(
    origin: origin,
    strict: strict,
    allowExternal: allowExternal,
    nonce: nonce,
  );
  final bridge = buildBridgeScript(nonce: strict ? nonce : '');
  return '<!doctype html><html lang="ja"><head>'
      '<meta charset="utf-8">'
      '<meta name="viewport" '
      'content="width=device-width, initial-scale=1">'
      '<meta http-equiv="Content-Security-Policy" '
      'content="${escapeAttr(csp)}">'
      '<meta name="referrer" content="no-referrer">'
      '<style>$kNormalizeCss</style>'
      '$bridge'
      '</head><body>$safeHtml</body></html>';
}

String _bridgeJs() {
  return r'''
(function(){
  function post(m){
    try{
      if(window.TouitsuBridge && window.TouitsuBridge.postMessage){
        window.TouitsuBridge.postMessage(JSON.stringify(m));
      }
    }catch(e){}
  }
  function measure(){
    var de=document.documentElement, b=document.body;
    if(de) de.style.height='auto';
    if(b) b.style.height='auto';
    var h=de?de.scrollHeight:0;
    if(b && b.scrollHeight>h) h=b.scrollHeight;
    post({type:'measure', height:h});
  }
  window.__touitsuMeasure = measure;
  var lastSelection='';
  function reportSelection(){
    var sel=window.getSelection?window.getSelection():null;
    if(!sel || sel.isCollapsed) return;
    var text=String(sel);
    if(!text || !text.trim()) return;
    var r=sel.rangeCount?sel.getRangeAt(0).getBoundingClientRect():null;
    var rect=r?{left:r.left,top:r.top,right:r.right,bottom:r.bottom,
      width:r.width,height:r.height}:null;
    var sig=text+'|'+(rect?[rect.left,rect.top,rect.width,rect.height].join(','):'');
    if(sig===lastSelection) return;
    lastSelection=sig;
    post({type:'selection', text:text, rect:rect});
  }
  var selTimer=0;
  document.addEventListener('selectionchange', function(){
    if(selTimer) clearTimeout(selTimer);
    selTimer=setTimeout(reportSelection, 180);
  }, false);
  document.addEventListener('touchend', function(){
    setTimeout(reportSelection, 60);
  }, {passive:true});
  document.addEventListener('mouseup', function(){
    setTimeout(reportSelection, 0);
  }, false);
  // Some Android WebViews do not start native selection on long-press.
  // After a stationary 600ms touch, if there is still no selection, select
  // the word-like segment under the finger so the "查…" bubble still works.
  var touchTimer=0, touchX=0, touchY=0;
  function selectWordAt(x,y){
    try{
      var range=null;
      if(document.caretRangeFromPoint){
        range=document.caretRangeFromPoint(x,y);
      }else if(document.caretPositionFromPoint){
        var pos=document.caretPositionFromPoint(x,y);
        if(pos){range=document.createRange();range.setStart(pos.offsetNode,pos.offset);range.collapse(true);}
      }
      if(!range||range.startContainer.nodeType!==3) return false;
      var node=range.startContainer;
      var text=node.textContent||'';
      var offset=range.startOffset;
      if(window.Intl&&Intl.Segmenter){
        var segments=Array.from(new Intl.Segmenter('ja',{granularity:'word'}).segment(text));
        for(var i=0;i<segments.length;i++){
          var seg=segments[i];
          if(offset>=seg.index&&offset<seg.index+seg.segment.length){
            if(!seg.isWordLike) return false;
            var r=document.createRange();
            r.setStart(node,seg.index);
            r.setEnd(node,seg.index+seg.segment.length);
            var sel=window.getSelection();
            sel.removeAllRanges();
            sel.addRange(r);
            return true;
          }
        }
        return false;
      }
      var isWord=function(ch){return /[\p{L}\p{N}\p{M}々〆〇ー]/u.test(ch);};
      var start=offset,end=offset;
      while(start>0&&isWord(text[start-1])) start--;
      while(end<text.length&&isWord(text[end])) end++;
      if(start===end) return false;
      var r2=document.createRange();
      r2.setStart(node,start);
      r2.setEnd(node,end);
      var sel2=window.getSelection();
      sel2.removeAllRanges();
      sel2.addRange(r2);
      return true;
    }catch(e){return false;}
  }
  document.addEventListener('touchstart', function(e){
    if(e.touches.length!==1) return;
    var t=e.touches[0];
    touchX=t.clientX; touchY=t.clientY;
    if(touchTimer) clearTimeout(touchTimer);
    touchTimer=setTimeout(function(){
      touchTimer=0;
      var sel=window.getSelection?window.getSelection():null;
      if(sel&&!sel.isCollapsed) return;
      if(selectWordAt(touchX,touchY)) reportSelection();
    },600);
  }, {passive:true});
  document.addEventListener('touchmove', function(e){
    if(e.touches.length!==1) return;
    var t=e.touches[0];
    if(Math.abs(t.clientX-touchX)>10||Math.abs(t.clientY-touchY)>10){
      if(touchTimer){clearTimeout(touchTimer);touchTimer=0;}
    }
  }, {passive:true});
  window.addEventListener('scroll', function(){
    post({type:'scroll'});
  }, {passive:true});
  document.addEventListener('click', function(e){
    var a=e.target&&e.target.closest?e.target.closest('a'):null;
    if(!a) return;
    var entry=a.getAttribute('data-entry');
    if(entry){
      e.preventDefault();
      post({type:'entry', word:entry});
      return;
    }
    var href=a.getAttribute('href')||'';
    if(/\/r\?/.test(href) &&
       /\.(mp3|wav|ogg|m4a|spx|aac|opus|flac)(\?|$)/i.test(href)){
      e.preventDefault();
      try{ new Audio(href).play(); }catch(err){}
      post({type:'audio', url:href});
    }
  }, false);
  if(document.readyState==='complete'){
    measure();
  }else{
    window.addEventListener('load', measure);
  }
  if(window.ResizeObserver && document.body){
    try{ new ResizeObserver(function(){measure()}).observe(document.body); }catch(e){}
  }
  setTimeout(measure,300);
  setTimeout(measure,1200);
})();
''';
}
