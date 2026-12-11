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
  // Android's own selection requires a long press and then fiddly handles.
  // Replace it with a held-touch selection: after 100ms without a scroll
  // gesture the page is locked, the character under the finger is the anchor,
  // and every move extends an inclusive character range to the finger. The
  // overlay is the live selection; releasing reports it immediately.
  var selStyle=document.createElement('style');
  selStyle.textContent=
    'html,body{-webkit-user-select:none!important;user-select:none!important;'+
    '-webkit-touch-callout:none!important;touch-action:pan-y!important}'+
    'body.touitsu-selecting{touch-action:none!important;overflow:hidden!important}'+
    'input,textarea,[contenteditable="true"]{-webkit-user-select:text!important;'+
    'user-select:text!important}';
  (document.head||document.documentElement).appendChild(selStyle);

  var selStart=null, selRange=null, selActive=false;
  var selScrolling=false, selMulti=false, selStartX=0, selStartY=0;
  var selTimer=0, selOverlay=null;
  // In the Flutter host, PlatformView caches the pointer sequence until the
  // 100ms long-press recognizer wins and flushes it. That recognizer calls
  // __touitsuBeginAt with the finger position; JS must not run a second hold
  // timer (which would turn quick taps into selections). Standalone
  // browser/test pages keep the full JS hold gate.
  var selHostManaged=/[?&]host=flutter(?:&|$)/.test(location.search);
  var selHoldMs=100;

  function clearSelectionOverlay(){
    if(selOverlay&&selOverlay.parentNode) selOverlay.parentNode.removeChild(selOverlay);
    selOverlay=null;
  }
  function ensureSelectionOverlay(){
    if(selOverlay) return selOverlay;
    selOverlay=document.createElement('div');
    selOverlay.setAttribute('data-touitsu-selection','');
    selOverlay.style.cssText='position:fixed;left:0;top:0;right:0;bottom:0;'+
      'pointer-events:none;z-index:2147483647;overflow:hidden;';
    document.documentElement.appendChild(selOverlay);
    return selOverlay;
  }
  function rangeAt(x,y){
    try{
      var range=null;
      if(document.caretRangeFromPoint){
        range=document.caretRangeFromPoint(x,y);
      }else if(document.caretPositionFromPoint){
        var pos=document.caretPositionFromPoint(x,y);
        if(pos){
          range=document.createRange();
          range.setStart(pos.offsetNode,pos.offset);
          range.collapse(true);
        }
      }
      return range;
    }catch(e){return null;}
  }
  function characterRangeAtPoint(node,index,x,y){
    var data=node.data||'';
    if(!data.length) return null;
    var center=Math.min(Math.max(index,0),data.length-1);
    var lo=Math.max(0,center-3);
    var hi=Math.min(data.length-1,center+3);
    var best=null,bestDist=1e9;
    for(var i=lo;i<=hi;i++){
      var r=document.createRange();
      r.setStart(node,i);
      r.setEnd(node,Math.min(i+1,data.length));
      var rect=r.getBoundingClientRect();
      if(rect.width<=0||rect.height<=0) continue;
      if(x>=rect.left-1&&x<=rect.right+1&&
         y>=rect.top-1&&y<=rect.bottom+1){
        return r;
      }
      var dx=x<rect.left?rect.left-x:(x>rect.right?x-rect.right:0);
      var dy=y<rect.top?rect.top-y:(y>rect.bottom?y-rect.bottom:0);
      var distance=dx*dx+dy*dy;
      if(distance<bestDist){
        bestDist=distance;
        best=r;
      }
    }
    return best;
  }
  // The Range API represents a caret *between* characters. This returns the
  // one-character range under the finger, so a selection over two endpoint
  // characters is closed (both are included) rather than ending between them.
  function charRangeAt(x,y){
    var caret=rangeAt(x,y);
    if(!caret) return null;
    var node=caret.startContainer;
    if(node.nodeType===3){
      return characterRangeAtPoint(node,caret.startOffset,x,y);
    }
    try{
      var hit=document.elementFromPoint?document.elementFromPoint(x,y):null;
      var host=hit||(node.nodeType===1?node:node.parentElement);
      if(!host) return null;
      var walker=document.createTreeWalker(host,NodeFilter.SHOW_TEXT,null);
      var best=null,bestDist=1e9;
      while(walker.nextNode()){
        var text=walker.currentNode;
        var data=text.data||'';
        if(!data) continue;
        for(var i=0;i<data.length;i++){
          var r=document.createRange();
          r.setStart(text,i);
          r.setEnd(text,Math.min(i+1,data.length));
          var rect=r.getBoundingClientRect();
          if(rect.width<=0||rect.height<=0) continue;
          if(x>=rect.left-1&&x<=rect.right+1&&
             y>=rect.top-1&&y<=rect.bottom+1){
            return r;
          }
          var dx=x<rect.left?rect.left-x:(x>rect.right?x-rect.right:0);
          var dy=y<rect.top?rect.top-y:(y>rect.bottom?y-rect.bottom:0);
          var distance=dx*dx+dy*dy;
          if(distance<bestDist){
            bestDist=distance;
            best=r;
          }
        }
      }
      return best;
    }catch(e){return null;}
  }
  function rangeBetween(a,b){
    if(!a||!b) return null;
    try{
      var range=document.createRange();
      var cmp=a.compareBoundaryPoints(Range.START_TO_START,b);
      if(cmp<=0){
        range.setStart(a.startContainer,a.startOffset);
        range.setEnd(b.startContainer,b.endOffset);
      }else{
        range.setStart(b.startContainer,b.startOffset);
        range.setEnd(a.startContainer,a.endOffset);
      }
      return range;
    }catch(e){return null;}
  }
  function rangeBounds(range){
    var rects=range.getClientRects();
    var left=1e9,top=1e9,right=-1e9,bottom=-1e9;
    for(var i=0;i<rects.length;i++){
      var r=rects[i];
      if(r.width<=0&&r.height<=0) continue;
      if(r.left<left) left=r.left;
      if(r.top<top) top=r.top;
      if(r.right>right) right=r.right;
      if(r.bottom>bottom) bottom=r.bottom;
    }
    if(right<left||bottom<top){
      var single=range.getBoundingClientRect();
      left=single.left;top=single.top;right=single.right;bottom=single.bottom;
    }
    return {left:left,top:top,right:right,bottom:bottom,
      width:Math.max(0,right-left),height:Math.max(0,bottom-top)};
  }
  function paintRange(range){
    var rects=range.getClientRects();
    var box=ensureSelectionOverlay();
    box.textContent='';
    for(var i=0;i<rects.length;i++){
      var r=rects[i];
      if(r.width<=0||r.height<=0) continue;
      var mark=document.createElement('div');
      mark.style.cssText='position:absolute;left:'+r.left+'px;top:'+r.top+
        'px;width:'+r.width+'px;height:'+r.height+
        'px;background:rgba(47,111,237,0.26);border-radius:2px;';
      box.appendChild(mark);
    }
  }
  function setSelecting(on){
    if(!document.body) return;
    if(on) document.body.classList.add('touitsu-selecting');
    else document.body.classList.remove('touitsu-selecting');
  }
  function clearSelectionState(){
    if(selTimer){clearTimeout(selTimer);selTimer=0;}
    selStart=null;selRange=null;
    selActive=false;selScrolling=false;
    setSelecting(false);
    clearSelectionOverlay();
  }
  function abortSelection(){
    clearSelectionState();
  }
  function startSelectionAt(x,y){
    var anchor=charRangeAt(x,y);
    if(!anchor) return false;
    selActive=true;
    selStart=anchor;
    selRange=anchor;
    setSelecting(true);
    paintRange(anchor);
    return true;
  }
  function armSelectionTimer(){
    // The Flutter host drives the 100ms hold through its platform-view
    // recognizer; a JS timer would start a second hold on cached events.
    if(selHostManaged) return;
    if(selTimer) clearTimeout(selTimer);
    selTimer=setTimeout(function(){
      selTimer=0;
      if(selMulti||selActive) return;
      if(!startSelectionAt(selStartX,selStartY)) selScrolling=true;
    },selHoldMs);
  }
  function reportRange(range){
    var text=String(range).replace(/\s+/g,' ').trim();
    if(!text) return;
    post({type:'selection', text:text, rect:rangeBounds(range)});
  }
  window.__touitsuClearSelection=clearSelectionState;
  window.__touitsuBeginAt=function(x,y){
    if(selMulti||selActive) return false;
    return startSelectionAt(x,y);
  };

  function editableTarget(target){
    return !!(target && (target.tagName==='INPUT'||target.tagName==='TEXTAREA'||
      target.isContentEditable));
  }
  document.addEventListener('selectstart', function(e){
    // The only selection is our programmatic Range/overlay. Keep native
    // editing behaviour for any form field a dictionary may embed.
    if(!editableTarget(e.target)) e.preventDefault();
  }, false);
  document.addEventListener('contextmenu', function(e){
    if(!editableTarget(e.target)) e.preventDefault();
  }, false);

  document.addEventListener('touchstart', function(e){
    if(editableTarget(e.target)){
      abortSelection();
      selScrolling=true;
      return;
    }
    if(e.touches.length!==1){
      abortSelection();
      selMulti=true;
      return;
    }
    selMulti=false;
    var t=e.touches[0];
    if(selHostManaged&&selActive){
      // The host long-press recognizer already started this selection.
      selStartX=t.clientX;
      selStartY=t.clientY;
      return;
    }
    abortSelection();
    selStartX=t.clientX;
    selStartY=t.clientY;
    // In host mode the Flutter LongPressGestureRecognizer calls
    // __touitsuBeginAt after 100ms. Standalone pages use this timer; a quick
    // flick still cancels it and remains a scroll.
    armSelectionTimer();
  }, {passive:true});

  document.addEventListener('touchmove', function(e){
    if(selMulti) return;
    if(e.touches.length!==1){
      abortSelection();
      selMulti=true;
      return;
    }
    if(selScrolling) return;
    var t=e.touches[0];
    var dx=t.clientX-selStartX;
    var dy=t.clientY-selStartY;
    if(!selActive){
      if(Math.abs(dx)>20||Math.abs(dy)>20){
        if(selTimer){clearTimeout(selTimer);selTimer=0;}
        selScrolling=true;
      }
      return;
    }
    // Locked: the page must not pan while the finger extends the selection.
    if(e.cancelable) e.preventDefault();
    var focus=charRangeAt(t.clientX,t.clientY);
    var range=rangeBetween(selStart,focus);
    if(!range) return;
    selRange=range;
    paintRange(range);
  }, {passive:false});

  document.addEventListener('touchend', function(e){
    if(selMulti){
      if(e.touches.length===0) selMulti=false;
      return;
    }
    if(selTimer){clearTimeout(selTimer);selTimer=0;}
    if(e.touches.length>0){
      abortSelection();
      return;
    }
    var finished=selRange;
    var hadSelection=selActive;
    selActive=false;
    selStart=null;
    selScrolling=false;
    selRange=null;
    setSelecting(false);
    if(hadSelection&&finished){
      if(e.cancelable) e.preventDefault();
      // Immediate: waiting for a timer here made the bubbles feel detached
      // from the finger lift.
      reportRange(finished);
    }else{
      clearSelectionOverlay();
    }
  }, {passive:false});

  document.addEventListener('touchcancel', function(e){
    abortSelection();
    selMulti=false;
  }, {passive:true});

  window.addEventListener('scroll', function(){
    if(!selActive) clearSelectionOverlay();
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
