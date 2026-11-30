// WebJS —— 注入页面的 JavaScript（照 Js.java / MainActivity 全文移植，不改逻辑）
// 唯一改动：安卓的 window.MoonTVNative.xxx 调用改成
// window.webkit.messageHandlers.moonTVNative.postMessage({type:'...', ...})，
// 消息格式见 WebEngine.swift 的 userContentController(_:didReceive:)。
// Swift 多行字符串：JS 里的反斜杠按原样写（\s、\d、\.、\/ 均不是 Swift 转义）；
// JS 里没有 "\(" 插值序列，也没有 """，可直接放进 """..."""。

import Foundation

enum WebJS {

    // MARK: - hookJS（照 Js.hook() 全文）

    /// 视频检测、全屏上报、锁倍速 1.0、隐藏倍速提示、图片代理修复、
    /// 双击播放/暂停、键盘快捷键、触摸滑动快进。
    /// window.__moonTvCancelHold / __moonTvEndGesture 保留（供手势层调）。
    static let hookJS = """
    (function(){var pending=false;function playing(){var a=document.querySelectorAll('video');for(var i=0;i<a.length;i++){if(a[i]&&!a[i].paused)return a[i];}return null;}function anyVideo(){var a=document.querySelectorAll('video');for(var i=0;i<a.length;i++){if(a[i])return a[i];}return null;}function covers(x){try{var r=x.getBoundingClientRect();return r.width>=window.innerWidth*0.85&&r.height>=window.innerHeight*0.75;}catch(e){return false;}}function cssFull(x){try{var n=x;for(var i=0;i<10&&n;i++,n=n.parentElement){var s=getComputedStyle(n);if(s&&s.position==='fixed'){var r=n.getBoundingClientRect();if(r.width>=window.innerWidth*0.9&&r.height>=window.innerHeight*0.85)return true;}}}catch(e){}return false;}function playingFull(){var x=playing();return !!x&&(covers(x)||cssFull(x));}function active(){var x=anyVideo();if(!x)return false;if(document.fullscreenElement||document.webkitFullscreenElement)return true;try{var r=x.getBoundingClientRect();return r.width>=window.innerWidth*0.45&&r.height>=window.innerHeight*0.35;}catch(e){return false;}}function post(t,v){try{if(window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.moonTVNative){window.webkit.messageHandlers.moonTVNative.postMessage({type:t,value:v});}}catch(e){}}function send(on){if(on===window.__moonTvLast)return;window.__moonTvLast=on;post('setPlayerFullscreen',!!on);}function sendActive(on){if(on===window.__moonTvActive)return;window.__moonTvActive=on;post('setVideoActive',!!on);}function sendPlaying(on){if(on===window.__moonTvPlaying)return;window.__moonTvPlaying=on;post('setVideoPlaying',!!on);}function webFs(){try{if(document.fullscreenElement||document.webkitFullscreenElement)return true;var x=anyVideo();if(!x)return false;return cssFull(x);}catch(e){return false;}}function sendWebFs(on){if(on===window.__moonTvWebFs)return;window.__moonTvWebFs=on;post('setWebFullscreen',!!on);}function check(){try{var fs=!!(document.fullscreenElement||document.webkitFullscreenElement);if(!fs)fs=playingFull();send(fs);sendActive(active());sendWebFs(webFs());sendPlaying(!!playing());}catch(e){}}function schedule(){if(pending)return;pending=true;setTimeout(function(){pending=false;check();},150);}function fixRate(x){try{var r=x.playbackRate;if(r!==0&&Math.abs(r-1)>0.01){if(window.__moonTvRawSet)window.__moonTvRawSet.call(x,1);else x.playbackRate=1;}}catch(e){}}function scanRate(){try{var a=document.querySelectorAll('video');for(var i=0;i<a.length;i++){fixRate(a[i]);}}catch(e){}}function lockRate(){try{if(window.__moonTvRateLocked)return;var P=window.HTMLMediaElement&&window.HTMLMediaElement.prototype;if(!P)return;var ns=['playbackRate','defaultPlaybackRate'];for(var k=0;k<ns.length;k++){var name=ns[k],d=Object.getOwnPropertyDescriptor(P,name);if(!d||!d.get||!d.set||d.configurable===false)continue;if(name==='playbackRate')window.__moonTvRawSet=d.set;(function(n,desc){Object.defineProperty(P,n,{configurable:true,enumerable:desc.enumerable,get:function(){return desc.get.call(this);},set:function(v){var x=Number(v);if(!isFinite(x))x=1;desc.set.call(this,(x===0||Math.abs(x-1)<0.001)?x:1);}});})(name,d);}window.__moonTvRateLocked=true;}catch(e){}}function eachDoc(fn){try{fn(document);}catch(e){}try{var fs=document.querySelectorAll('iframe');for(var i=0;i<fs.length;i++){try{var d=fs[i].contentDocument;if(d)fn(d);}catch(x){}}}catch(e){}}var HINT='data-moontv-speed-hint';function installHintCss(doc){try{if(!doc||doc.getElementById('__moonTvHintCss'))return;var s=doc.createElement('style');s.id='__moonTvHintCss';s.textContent='[data-moontv-speed-hint]{display:none!important;visibility:hidden!important;opacity:0!important;pointer-events:none!important}'+'[data-moontv-speed-hint]::before,[data-moontv-speed-hint]::after,'+'.art-fast-forward::before,.art-fast-forward::after,'+'[class*="fast-forward"]::before,[class*="fast-forward"]::after,'+'[class*="fastForward"]::before,[class*="fastForward"]::after'+'{content:none!important;display:none!important;opacity:0!important;visibility:hidden!important}'+'[class*="speed-tip"],[class*="speed-hint"],[class*="speedHint"],[class*="long-press-tip"],[id*="speed-tip"]'+'{display:none!important;visibility:hidden!important;opacity:0!important;pointer-events:none!important}';(doc.head||doc.documentElement).appendChild(s);}catch(e){}}function hintLike(e){try{var c=(typeof e.className==='string')?e.className:'';var id=(typeof e.id==='string')?e.id:'';if(e.querySelector&&e.querySelector('video'))return false;if(/(^|\\s)(artplayer|art-player|art-video|art-mask|art-controls|art-layers)(\\s|$)/i.test(c))return false;try{var r=e.getBoundingClientRect();if(r.width>=window.innerWidth*0.8&&r.height>=window.innerHeight*0.6)return false;}catch(x){}var t=(e.textContent||'').trim();if(t&&t.length<=24&&e.children.length<=3&&/配速|倍速|长按加速|^[xX]\\s*\\d+(?:\\.\\d+)?$|^\\d+(?:\\.\\d+)?\\s*[xX倍]$/.test(t))return true;if(e.children.length<=4&&/(?:speed|rate|longpress|long-press)[-_a-z0-9]*(?:tip|tips|hint|toast|notice|overlay|popup|label|indicator|badge)/i.test(c+' '+id))return true;}catch(e){}return false;}function hideHints(doc){try{if(!doc||!doc.body)return;var list=doc.body.querySelectorAll('div,span,p,li,em,strong,b,i,small,label,button,h1,h2,h3,h4,h5,h6,section,header,aside,article,a');for(var i=0;i<list.length;i++){var e=list[i];if(e.hasAttribute&&e.hasAttribute(HINT))continue;if(hintLike(e)){e.setAttribute(HINT,'1');try{e.style.setProperty('display','none','important');}catch(x){}}}}catch(e){}}function killFastForward(doc){try{if(!doc||!doc.body)return;var list=doc.body.querySelectorAll('[class*="fast-forward"],[class*="fastForward"]');for(var i=0;i<list.length;i++){var e=list[i];var c=(typeof e.className==='string')?e.className:'';if(!c)continue;var p=c.split(/\\s+/),out=[],ch=false;for(var j=0;j<p.length;j++){if(/fast-forward|fastForward/i.test(p[j])){ch=true;}else out.push(p[j]);}if(ch)e.className=out.join(' ');}}catch(e){}}function cleanDoc(doc){try{killFastForward(doc);hideHints(doc);}catch(e){}}function cleanup(){try{if(!document.querySelector('video'))return;scanRate();eachDoc(cleanDoc);}catch(e){}}var hideQueued=false;function queueHide(){if(hideQueued)return;hideQueued=true;setTimeout(function(){hideQueued=false;cleanup();},0);}function synthTouch(type){try{var ev;if(typeof Event==='function'){ev=new Event(type,{bubbles:true,cancelable:true});}else{ev=document.createEvent('Event');ev.initEvent(type,true,true);}try{ev.__moonTvSynth=true;}catch(x){}try{Object.defineProperty(ev,'touches',{value:[]});Object.defineProperty(ev,'changedTouches',{value:[]})}catch(x){}document.dispatchEvent(ev);}catch(e){}}function cancelHold(){try{synthTouch('touchmove');cleanup();}catch(e){}}function endGesture(){try{synthTouch('touchend');cleanup();}catch(e){}}var tapAt=0,tapCount=0,tapPaused=null;function inVideoArea(e){try{var t=e.target;if(!t)return false;if(t.tagName==='VIDEO')return true;if(t.closest&&t.closest('video'))return true;var c=(typeof t.className==='string')?t.className:'';if(/(artplayer|art-player|art-mask|art-video|art-poster|art-layer|art-controls|art-bottom|art-top)/i.test(c))return true;if(t.closest&&t.closest('.artplayer,.art-player,.art-mask,.art-controls'))return true;}catch(e){}return false;}function onTapClick(e){try{var x=anyVideo();if(!x)return;if(!inVideoArea(e)&&!playingFull())return;var now=Date.now();if(now-tapAt>320||tapCount===0){tapAt=now;tapPaused=x.paused;tapCount=1;return;}tapAt=now;tapCount++;if(tapCount===2){tapCount=0;var was=tapPaused;setTimeout(function(){try{var v=anyVideo();if(!v)return;if(v.paused===was){v.paused?v.play():v.pause();}}catch(err){}},140);}}catch(e){}}var IMG_PROXY='/api/image-proxy?url=';function imgSelfProxy(u){try{return IMG_PROXY+encodeURIComponent(u);}catch(e){return null;}}function imgDecodeSelf(u){try{var p=u.indexOf(IMG_PROXY);if(p<0)return null;return decodeURIComponent(u.slice(p+IMG_PROXY.length).split('&')[0]);}catch(e){return null;}}function imgCandidate(u){try{if(!u||/^(data|blob|about|javascript):/i.test(u))return false;return /^https?:\\/\\//i.test(u);}catch(e){return false;}}function fixBrokenImage(img){try{if(!img||img.tagName!=='IMG')return;var step=+(img.getAttribute('data-moontv-img-step')||'0');if(step>=2)return;var src=img.getAttribute('src')||'';var raw=imgDecodeSelf(src),next=null;if(step===0){if(raw)next=raw;else if(imgCandidate(src))next=imgSelfProxy(src);}else if(raw)next=raw;if(!next||next===src)return;img.setAttribute('data-moontv-img-step',String(step+1));try{img.setAttribute('referrerPolicy','no-referrer');}catch(x){}try{img.removeAttribute('srcset');}catch(x){}img.setAttribute('src',next);}catch(e){}}function scanBrokenImages(){try{var a=document.querySelectorAll('img');for(var i=0;i<a.length;i++){var x=a[i];if(x.complete&&(x.naturalWidth||0)===0&&(x.getAttribute('src')||''))fixBrokenImage(x);}}catch(e){}}if(!window.__moonTvHooked){window.__moonTvHooked=true;lockRate();eachDoc(installHintCss);window.__moonTvCancelHold=function(){try{cancelHold();}catch(e){}};window.__moonTvEndGesture=function(){try{endGesture();}catch(e){}};['fullscreenchange','webkitfullscreenchange','play','pause','ended','seeked','resize','orientationchange','visibilitychange'].forEach(function(n){document.addEventListener(n,check,true);});if(window.MutationObserver){try{new MutationObserver(function(ms){if(!document.querySelector('video'))return;try{var hit=false;for(var i=0;i<ms.length;i++){var m=ms[i];if((m.addedNodes&&m.addedNodes.length)||m.type==='characterData'||m.attributeName==='class'){hit=true;break;}}if(hit)queueHide();else schedule();}catch(e){schedule();}scanRate();}).observe(document.documentElement,{childList:true,subtree:true,characterData:true,attributes:true,attributeFilter:['style','class']});}catch(e){}}setInterval(check,1500);setInterval(function(){try{var x=playing();if(x){post('onProgress',{current:x.currentTime||0,duration:x.duration||0,src:x.currentSrc||''});}}catch(e){}},5000);document.addEventListener('ratechange',function(e){try{var t=e.target;if(t&&t.tagName==='VIDEO')fixRate(t);}catch(e){}},true);document.addEventListener('play',function(){try{scanRate();check();}catch(e){}},true);document.addEventListener('click',onTapClick,true);document.addEventListener('click',function(e){try{var t=e.target,n=t;for(var i=0;i<4&&n;i++,n=n.parentElement){var c=(typeof n.className==='string'?n.className:'')+' '+(n.getAttribute('title')||'')+' '+(n.getAttribute('aria-label')||'');if(/fullscreen|full-screen|全屏/i.test(c)){window.__moonTvFsBtn=n;break;}}}catch(err){}},true);document.addEventListener('keydown',function(e){try{var x=playing();if(!x)return;if(e.keyCode===32){e.preventDefault();x.paused?x.play():x.pause();}else if(e.keyCode===37){x.currentTime=Math.max(0,x.currentTime-10);}else if(e.keyCode===39){x.currentTime=Math.min(x.duration||0,x.currentTime+10);}else if(e.keyCode===70){if(document.fullscreenElement){document.exitFullscreen();}else if(x.requestFullscreen){x.requestFullscreen();}}}catch(e){}},true);var sx=0,sy=0,base=0,seeking=false,lastSeek=0;window.addEventListener('touchstart',function(e){try{if(!e.touches||e.touches.length!==1)return;var t0=e.target;for(var k0=0,n0=t0;n0&&k0<4;k0++,n0=n0.parentElement){var c0=(typeof n0.className==='string'?n0.className:'')+' '+(n0.getAttribute('title')||'')+' '+(n0.getAttribute('aria-label')||'');if(/fullscreen|full-screen|全屏/i.test(c0)){if(!webFs()){try{post('requestNativeFullscreen',true);}catch(x){}}return;}}sx=e.touches[0].clientX;sy=e.touches[0].clientY;var x=playing();base=x?(x.currentTime||0):0;seeking=false;}catch(e){}},{capture:true,passive:true});window.addEventListener('touchend',function(){seeking=false;},{capture:true,passive:true});window.addEventListener('touchcancel',function(){seeking=false;},{capture:true,passive:true});document.addEventListener('touchmove',function(e){try{if(!e.touches||e.touches.length!==1)return;var x=playing();if(!x)return;var dx=e.touches[0].clientX-sx,dy=e.touches[0].clientY-sy;if(!seeking&&(Math.abs(dx)<40||Math.abs(dx)<Math.abs(dy)*1.6))return;seeking=true;var now=Date.now();if(now-lastSeek<80)return;lastSeek=now;var dt=dx/window.innerWidth*120;x.currentTime=Math.max(0,Math.min(x.duration||0,base+dt));}catch(e){}},true);document.addEventListener('error',function(e){try{if(e.target&&e.target.tagName==='IMG')fixBrokenImage(e.target);}catch(x){}},true);setInterval(function(){try{scanBrokenImages();}catch(e){}},1500);}lockRate();eachDoc(installHintCss);cleanup();check();scanBrokenImages();})();
    """

    // MARK: - mangaPopupFixJS（照 Js.MANGA_POPUP_FIX 全文）

    /// 漫画页点击劫持修复：捕获阶段拦下章节/卡片/上下章链接点击自己跳章节；
    /// window.open 改成同页打开；藏横幅 CSS（.adshow/.bannersUite/.adCode/
    /// .ad-container/.exoads/ins.adsbygoogle），id __moonTvNoAds，重复注入不重复建。
    static let mangaPopupFixJS = """
    (function(){try{if(window.__moonTvMangaFix)return;window.__moonTvMangaFix=true;document.addEventListener('click',function(e){try{var a=(e.target&&e.target.closest)?e.target.closest('a[href]'):null;if(!a)return;if(!a.closest('.chapteritem,.slicarda,#nextchaptera,#prevchaptera'))return;e.preventDefault();e.stopPropagation();window.location.href=a.href;}catch(err){}},true);window.open=function(u){try{if(u){window.location.href=u;}}catch(err){}return null;};var st=document.createElement('style');st.id='__moonTvNoAds';st.textContent='.adshow,.bannersUite,.adCode,.ad-container,.exoads,ins.adsbygoogle{display:none!important;}';(document.head||document.documentElement).appendChild(st);}catch(err){}})();
    """

    // MARK: - blockedImageProxyJS（被拦图床绕过 + 输入框键盘避让，通用网页修复）

    /// 两件事（WKUserScript，documentEnd 注入，WebEngine 注册）：
    /// ① 被拦图床绕过：*.cdndm5.com（漫本漫画封面）与 public.komiic.com
    /// 被 iPhone 分流代理拦，WebView 里图出不来；改写成
    /// https://images.weserv.nl/?url=<原地址>（VM 已验通：漫本真封面
    /// mhfm5us.cdndm5.com 回 200 image/jpeg）。已绕过的、data:/blob: 的
    /// 跳过；改过的打 data-free-img-proxied 标记，永不重复改；MutationObserver
    /// 盯新增节点与 src 变化（搜索结果是动态加的），error 捕获阶段再补一次
    /// （懒加载图失败时改）；改 src 时顺手摘 srcset，免得浏览器又从原站取。
    /// 与 hookJS 的图片逻辑不冲突：hookJS 只处理 MoonTV 的 /api/image-proxy，
    /// 这里只认 cdndm5 / public.komiic.com 两个 host。
    /// 漫本主页分类圆圈不出的真因（用户 2026-11-30 17:38 澄清后 VM 查实，
    /// 修正“cdndm5 被代理拦”的旧说法）：/search/ 页 12 个分类圆圈是 <img>，
    /// src 全是 http://mhfm*us.cdndm5.com/tag/manbennew/…（13 张 http 图，
    /// 另 12 张 https 是站内图标），且带 style="visibility:hidden" +
    /// onload="this.style.visibility='visible'"；https 页里的 http 图是
    /// 混合内容，WKWebView 不加载，onload 永不触发，图就一直藏着，只剩灰
    /// 占位圈。而搜索结果页的封面全是 https://（0 张 http、26 张 https），
    /// 所以搜索有图、主页分类没图——对照一致。本改写按 hostname 认 host，
    /// http:// 的分类图同样改到 wsrv.nl 的 https 地址（VM 已验该 exact URL
    /// 回 200 image/jpeg），新 src 加载成功触发 onload，图随即现形。
    /// ② 输入框键盘避让：input/textarea/contenteditable 获焦 300ms 后
    /// scrollIntoView({block:'center'})，把输入框滚到键盘上方（owlook 搜索
    /// 时键盘挡输入框，用户 2026-11-30 报）。全站生效，获焦滚动无害。
    /// ③ 漫本章节图不走代理（5f04be9 真机白页 + “?” 的根因，VM 查实）：
    /// 章节图在 manhua*cdn*.cdndm5.com，是带 key/uk/hkey 签名的 URL，
    /// CDN 做了 Referer 防盗链——无 Referer 回 403，有 Referer: manben.com
    /// 回 200 image/jpeg；wsrv.nl 代取时不带 Referer，源站回 403、wsrv 回
    /// 404，所以代理章节图必定失败。这类 URL（host 以 manhua 开头，或带
    /// key= + uk=）一律跳过改写，让 WebView 直接取（浏览器自带 manben
    /// Referer；改写前老包里搜索封面能直接出来，证明 WebView 直连
    /// *.cdndm5.com 通）。
    /// ④ data-src 也改写：漫本章节页是懒加载（chapter.js 建
    /// <img class="lazy" src=占位图 data-src=真地址>，lazyloadimg.js 的
    /// setImgSrc 把 data-src 拷到 src，loadMore 用 new Image() 读 data-src
    /// 预加载、成功才继续下一张；data-src 不改，预加载取原地址被拦、onload
    /// 永不触发，链就断在第一张）。src 与 data-src 分开改写（各打各的标记），
    /// MutationObserver 也盯 data-src 变化。
    static let blockedImageProxyJS = """
    (function(){if(window.__freeWebFix)return;window.__freeWebFix=true;var PROXY='https://images.weserv.nl/?url=';function blockedHost(u){try{var h=new URL(u,location.href).hostname;return h==='public.komiic.com'||h==='cdndm5.com'||h.endsWith('.cdndm5.com');}catch(e){return false;}}function skipUrl(u){return !u||u.indexOf('images.weserv.nl')>=0||u.indexOf('data:')===0||u.indexOf('blob:')===0;}function isChapterImg(u){try{var h=new URL(u,location.href).hostname;if(h.indexOf('manhua')===0)return true;return u.indexOf('key=')>=0&&u.indexOf('uk=')>=0;}catch(e){return false;}}function rewriteSrc(img){try{if(!img||img.tagName!=='IMG')return;if(img.getAttribute('data-free-img-proxied'))return;var src=img.getAttribute('src')||'';if(!src||skipUrl(src)||!blockedHost(src)||isChapterImg(src))return;img.setAttribute('data-free-img-proxied','1');try{img.removeAttribute('srcset');}catch(x){}img.setAttribute('src',PROXY+encodeURIComponent(src));}catch(e){}}function rewriteDataSrc(img){try{if(!img||img.tagName!=='IMG')return;if(img.getAttribute('data-free-datasrc-proxied'))return;var d=img.getAttribute('data-src')||'';if(!d||skipUrl(d)||!blockedHost(d)||isChapterImg(d))return;img.setAttribute('data-free-datasrc-proxied','1');img.setAttribute('data-src',PROXY+encodeURIComponent(d));}catch(e){}}function rewriteImg(img){rewriteSrc(img);rewriteDataSrc(img);}function scan(root){try{var list=(root&&root.querySelectorAll)?root.querySelectorAll('img'):[];for(var i=0;i<list.length;i++)rewriteImg(list[i]);}catch(e){}}scan(document);document.addEventListener('error',function(e){try{var t=e.target;if(t&&t.tagName==='IMG')rewriteImg(t);}catch(x){}},true);if(window.MutationObserver){try{new MutationObserver(function(ms){for(var i=0;i<ms.length;i++){var m=ms[i];if(m.type==='attributes'&&m.target&&m.target.tagName==='IMG'){rewriteImg(m.target);continue;}var nodes=m.addedNodes||[];for(var j=0;j<nodes.length;j++){var n=nodes[j];if(!n)continue;if(n.tagName==='IMG'){rewriteImg(n);}else if(n.querySelectorAll){scan(n);}}}}).observe(document.documentElement,{childList:true,subtree:true,attributes:true,attributeFilter:['src','data-src']});}catch(e){}}document.addEventListener('focusin',function(e){try{var t=e.target;if(!t)return;var tag=t.tagName;if(tag!=='INPUT'&&tag!=='TEXTAREA'&&!t.isContentEditable)return;if(tag==='INPUT'){var ty=(t.type||'').toLowerCase();if(ty==='checkbox'||ty==='radio'||ty==='file'||ty==='submit'||ty==='button'||ty==='hidden'||ty==='range'||ty==='color')return;}setTimeout(function(){try{t.scrollIntoView({block:'center'});}catch(err){}},300);}catch(err){}},true);})();
    """

    // MARK: - ambienceTintJS（氛围色网页染色，B2）

    /// 网页染色：在页面上盖一层氛围色罩（透明度 0.06，不挡点击），颜色变化时
    /// 重新调用即更新同一层；全屏看视频时自动隐藏（fullscreenchange 监听）。
    /// 只盖在页面上，不读、不改页面内容；关掉时用 ambienceTintRemoveJS 摘掉。
    static func ambienceTintJS(hex: String) -> String {
        return "(function(){var id='free-ambience-tint';var el=document.getElementById(id);"
            + "var color='" + hex + "';"
            + "function sync(){if(!el)return;el.style.display=(document.fullscreenElement||document.webkitFullscreenElement)?'none':'block';}"
            + "if(!el){el=document.createElement('div');el.id=id;"
            + "el.style.cssText='position:fixed;left:0;top:0;right:0;bottom:0;pointer-events:none;z-index:2147483647;background:'+color+';opacity:0.06;';"
            + "(document.documentElement||document.body).appendChild(el);"
            + "document.addEventListener('fullscreenchange',sync);"
            + "document.addEventListener('webkitfullscreenchange',sync);}"
            + "else{el.style.background=color;}sync();})();"
    }

    /// 摘掉氛围色罩。
    static let ambienceTintRemoveJS = "(function(){var el=document.getElementById('free-ambience-tint');if(el)el.remove();})();"

    // MARK: - autoLoginJS（照 MainActivity.autoLoginJs）

    /// MoonTV 登录页自动登录（React 表单：原生 value setter + input 事件 +
    /// form.requestSubmit()，轮询 10 次、间隔 500ms）。
    /// 密码取 Secrets.autoLoginPassword（只引用，不写值），并做 \ 与 ' 转义。
    static var autoLoginJS: String {
        let pw = Secrets.autoLoginPassword
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return "(function(){var t=0;function a(){var p=document.getElementById('password');"
            + "if(p&&!p.value){var s=Object.getOwnPropertyDescriptor("
            + "window.HTMLInputElement.prototype,'value').set;"
            + "s.call(p,'" + pw + "');"
            + "p.dispatchEvent(new Event('input',{bubbles:true}));"
            + "setTimeout(function(){var f=p.form||p.closest('form');"
            + "if(f&&f.requestSubmit){f.requestSubmit();}"
            + "else{var b=document.querySelector('button[type=submit]');"
            + "if(b)b.click();}},300);return;}"
            + "t++;if(t<10)setTimeout(a,500);}a();})();"
    }

    /// MoonTV 自动登录的常驻监听（WKUserScript，documentEnd 注入）：
    /// 登录页是 Next.js SPA，跳 /login 常是客户端路由（不触发 didFinish，
    /// handlePageFinished 里的 autoLoginJS 跑不到），所以用 MutationObserver
    /// 盯着密码框出现就填密码提交；只认 moontv 域名 + /login，不碰别的站。
    /// 密码取 Secrets.autoLoginPassword（只引用，不写值），并做 \ 与 ' 转义。
    static var autoLoginObserverJS: String {
        let pw = Secrets.autoLoginPassword
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "'", with: "\\'")
        return "(function(){if(location.hostname.indexOf('moontv')<0||location.pathname.indexOf('/login')<0)return;"
            + "var pw='" + pw + "';function fill(){var p=document.getElementById('password')||document.querySelector('input[type=password]');"
            + "if(!p||p.value)return false;"
            + "var s=Object.getOwnPropertyDescriptor(window.HTMLInputElement.prototype,'value').set;"
            + "s.call(p,pw);p.dispatchEvent(new Event('input',{bubbles:true}));"
            + "setTimeout(function(){var f=p.form||p.closest('form');"
            + "if(f&&f.requestSubmit){f.requestSubmit();return;}"
            + "var b=document.querySelector('button[type=submit]');if(b)b.click();},300);return true;}"
            + "if(fill())return;var o=new MutationObserver(function(){if(fill())o.disconnect();});"
            + "o.observe(document.documentElement,{childList:true,subtree:true});"
            + "setTimeout(function(){o.disconnect();},30000);})();"
    }

    // MARK: - streamProbeJS（照 MainActivity.resolveFullscreenStream 的 JS）

    /// 取主播放器的流：优先取全屏元素里的视频，再取画面最大的那个；
    /// 只认 video 元素本身的地址：currentSrc（非 blob:）、再找 <source> 的 src、
    /// 再取 src 属性；拿不到返回 ''。
    static let streamProbeJS = """
    (function(){var a=document.querySelectorAll('video'),v=null,best=0;var fs=document.fullscreenElement||document.webkitFullscreenElement;if(fs){var f=fs.querySelector?fs.querySelector('video'):null;if(f)v=f;}if(!v){for(var i=0;i<a.length;i++){var x=a[i];if(!x)continue;var r=x.getBoundingClientRect?x.getBoundingClientRect():null;var area=r?r.width*r.height:0;if(area>best){best=area;v=x;}}}if(!v)v=document.querySelector('video');if(!v)return '';var src=v.currentSrc||'';if(src&&src.indexOf('blob:')!==0)return src;var s=v.querySelector?v.querySelector('source'):null;if(s&&s.src)return s.src;var at=v.getAttribute?v.getAttribute('src'):'';if(at)return at;return '';})();
    """

    // MARK: - exitFullscreenJS / forceExitFullscreenJS（照 MainActivity.exitWebFullscreen）

    /// 退出网页全屏：①真全屏（浏览器全屏 API）直接调 exitFullscreen；
    /// ②CSS 全屏点全屏切换钮（优先点 hook 记下的 __moonTvFsBtn，
    /// 再找带全屏字样的钮）。只在页面确实还处在网页全屏时才动。
    static let exitFullscreenJS = """
    (function(){try{var realFs=!!(document.fullscreenElement||document.webkitFullscreenElement);if(realFs){try{if(document.exitFullscreen)document.exitFullscreen();else if(document.webkitExitFullscreen)document.webkitExitFullscreen();}catch(e){}return;}var v=document.querySelector('video');if(!v)return;var n=v,fs=false;for(var i=0;i<10&&n;i++,n=n.parentElement){var s=getComputedStyle(n);if(s&&s.position==='fixed'){var r=n.getBoundingClientRect();if(r.width>=window.innerWidth*0.9&&r.height>=window.innerHeight*0.85){fs=true;break;}}}if(!fs)return;var b=window.__moonTvFsBtn;if(b&&b.isConnected){b.click();return;}var els=document.querySelectorAll('button,div,span,a,i'),btn=null;for(var j=0;j<els.length;j++){var c=((typeof els[j].className==='string')?els[j].className:'')+' '+(els[j].getAttribute('title')||'')+' '+(els[j].getAttribute('aria-label')||'');if(/fullscreen|full-screen|全屏/i.test(c)){btn=els[j];break;}}if(btn){btn.click();}}catch(e){}})();
    """

    /// 500ms 后硬退：还在全屏就把视频祖先里带全屏字样的 class 和内联 fixed 样式去掉。
    static let forceExitFullscreenJS = """
    (function(){try{var v=document.querySelector('video');if(!v)return;var n=v,fs=false;for(var i=0;i<10&&n;i++,n=n.parentElement){var s=getComputedStyle(n);if(s&&s.position==='fixed'){var r=n.getBoundingClientRect();if(r.width>=window.innerWidth*0.9&&r.height>=window.innerHeight*0.85){fs=true;break;}}}if(!fs)return;var m=v;for(var k=0;k<10&&m;k++,m=m.parentElement){if(typeof m.className==='string'){var cls=m.className.split(' '),keep=[];for(var q=0;q<cls.length;q++){if(cls[q]&&!/fullscreen|full-screen|全屏/i.test(cls[q]))keep.push(cls[q]);}m.className=keep.join(' ');}if(m.style&&m.style.position==='fixed')m.style.position='';}}catch(e){}})();
    """

    // MARK: - seekWebVideoJS（照 MainActivity.seekWebVideoToNativeResume）

    /// 把 video 拨到 ms/1000 秒（t>1 且 t<duration-1 才拨）。
    static func seekWebVideoJS(ms: Int64) -> String {
        let seconds = Double(ms) / 1000.0
        return "(function(){var v=document.querySelector('video');"
            + "if(!v||!isFinite(v.duration))return;"
            + "var t=\(seconds);"
            + "if(t>1&&t<v.duration-1){try{v.currentTime=t;}catch(e){}}})();"
    }

    // MARK: - probeNextEpisodeJS（照 MainActivity.probeNextEpisode）

    /// 在网页里找“下一集”链接（只认字面，找不到返回 ''）。
    static let probeNextEpisodeJS = """
    (function(){try{var a=document.querySelectorAll('a');for(var i=0;i<a.length;i++){var t=(a[i].textContent||'').trim();if(t.indexOf('下一集')>=0){return a[i].href||'';}}return '';}catch(e){return '';}})();
    """

    // MARK: - 滚动保存 / 恢复

    /// 滚回指定位置（window.scrollTo；内层 div 滚动的站滚不动，见注释）。
    static func scrollRestoreJS(y: Int) -> String {
        "(function(){try{if(window.__moonTvScrollToY){window.__moonTvScrollToY(\(y));return;}window.scrollTo(0,\(y));}catch(e){}})();"
    }

    /// 读当前主滚动位置（窗口滚动或内层滚动容器，哪个在滚读哪个）；
    /// 恢复重试时用：判断第一次恢复有没有滚到位。
    static let currentScrollJS = """
    (function(){try{if(window.__moonTvMainScrollY)return window.__moonTvMainScrollY();}catch(e){}return Math.round(window.scrollY||0);})();
    """

    // MARK: - scrollWatchJS（iOS 补充：500ms 上报 scrollY）

    /// 安卓用 WebView.setOnScrollChangeListener 读 scrollY；
    /// iOS 用 500ms 定时器读主滚动位置（窗口滚动，没有就读内层滚动容器，
    /// 有些站正文在内层 div 里滚，window.scrollY 一直是 0），变化时经
    /// moonTVNative 通道上报 {type:'scrollY', value:…}。回顶部按钮显隐由
    /// A 按 scrollY>300 判断。重复注入不重复建（window.__moonTvScrollWatch）。
    /// __moonTvFindScroller 每页最多探测一次（找到了就缓存，掉了再探），
    /// __moonTvMainScrollY / __moonTvScrollToY 供滚动恢复复用。
    static let scrollWatchJS = """
    (function(){try{if(window.__moonTvScrollWatch)return;window.__moonTvScrollWatch=true;window.__moonTvFindScroller=function(){try{if(window.__moonTvScrollerChecked)return window.__moonTvScroller||null;window.__moonTvScrollerChecked=true;var best=null,bestH=0;var all=document.querySelectorAll('div,main,article,section');for(var i=0;i<all.length;i++){var e=all[i];var sh=e.scrollHeight||0,ch=e.clientHeight||0;if(sh>ch+200&&sh>bestH){var oy='';try{oy=getComputedStyle(e).overflowY||'';}catch(x){}if(oy==='auto'||oy==='scroll'||oy==='overlay'){best=e;bestH=sh;}}}window.__moonTvScroller=best||null;return window.__moonTvScroller;}catch(e){return null;}};window.__moonTvMainScrollY=function(){try{var y=Math.round(window.scrollY||0);var s=window.__moonTvScroller;if(s&&!s.isConnected){window.__moonTvScroller=null;window.__moonTvScrollerChecked=false;s=null;}if(!s&&y===0)s=window.__moonTvFindScroller?window.__moonTvFindScroller():null;if(s){var t=Math.round(s.scrollTop||0);if(t>y)y=t;}return y;}catch(e){return Math.round(window.scrollY||0);}};window.__moonTvScrollToY=function(y){try{window.scrollTo(0,y);var s=window.__moonTvScroller;if(s&&!s.isConnected){window.__moonTvScroller=null;window.__moonTvScrollerChecked=false;s=null;}if(!s)s=window.__moonTvFindScroller?window.__moonTvFindScroller():null;if(s){try{s.scrollTop=y;}catch(e){}}}catch(e){}};var last=-1;setInterval(function(){try{var y=window.__moonTvMainScrollY();if(y===last)return;last=y;if(window.webkit&&window.webkit.messageHandlers&&window.webkit.messageHandlers.moonTVNative){window.webkit.messageHandlers.moonTVNative.postMessage({type:'scrollY',value:y});}}catch(e){}},500);}catch(e){}})();
    """

    // MARK: - nudgeJS（照 Js.nudge）

    /// 快进/快退指定秒数（正数前进，负数后退），只拨正在播的 video。
    static func nudgeJS(seconds: Int) -> String {
        "(function(){try{var a=document.querySelectorAll('video');for(var i=0;i<a.length;i++){if(!a[i].paused){a[i].currentTime=Math.max(0,Math.min(a[i].duration||0,a[i].currentTime+\(seconds)));return;}}}catch(e){}})();"
    }

    // MARK: - pauseAllVideosJS（照 PlayerHelper.pauseAllVideos）

    /// 停掉页面里全部 video（回主页/切分区时用，免得声音在后台继续放）。
    static let pauseAllVideosJS = """
    (function(){try{var a=document.querySelectorAll('video');for(var i=0;i<a.length;i++){try{a[i].pause();}catch(e){}}}catch(e){}})();
    """

    // MARK: - 读网页视频现位置 / 进度（照 MainActivity.launchNativePlayer / saveWebVideoProgress）

    /// 读正在播（有 currentSrc）的 video 现位置毫秒数，读不到返回 -1。
    static let livePositionJS = """
    (function(){var v=document.querySelector('video');if(!v||!v.currentSrc)return -1;return Math.floor((v.currentTime||0)*1000);})();
    """

    /// 读网页视频进度 "currentTime|duration|currentSrc"，没有返回 ''。
    static let webVideoProgressJS = """
    (function(){var v=document.querySelector('video');if(!v||!v.currentSrc)return '';return (v.currentTime||0)+'|'+(v.duration||0)+'|'+v.currentSrc;})();
    """
}
