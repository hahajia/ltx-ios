/* LTX 采集器（注入到源站页面里执行）
   与桌面端同一套协议：
     1) POST /api/crypto/session 做 ECDH(P-256) 握手
     2) HKDF-SHA256(salt=服务端 salt, info="ltx-api-response-v1:<sid>") 派生 AES-256-GCM 密钥
     3) 每个请求带 X-LTX-Session / X-LTX-Request，响应用 AES-GCM 解密（AAD 绑定 sid/rid/method/path/status/encoding）
   暴露 window.__ltx.fetchPage(offset, limit) → 返回该页 JSON 字符串 */
(function () {
  'use strict';
  if (window.__ltx && window.__ltx.__v === 1) return;

  var INFO = 'ltx-api-response-v1';
  var enc = new TextEncoder();
  var dec = new TextDecoder('utf-8');
  var sess = null;

  function b64u(buf) {
    var b = new Uint8Array(buf), s = '';
    for (var i = 0; i < b.length; i++) s += String.fromCharCode(b[i]);
    return btoa(s).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
  }
  function unb64u(str) {
    var t = atob(String(str).replace(/-/g, '+').replace(/_/g, '/'));
    var n = new Uint8Array(t.length);
    for (var i = 0; i < t.length; i++) n[i] = t.charCodeAt(i);
    return n;
  }

  async function negotiate(force) {
    if (!force && sess && sess.expiresAt > Date.now() + 5000) return sess;
    var kp = await crypto.subtle.generateKey({ name: 'ECDH', namedCurve: 'P-256' }, false, ['deriveBits']);
    var pub = new Uint8Array(await crypto.subtle.exportKey('raw', kp.publicKey));
    var r = await fetch('/api/crypto/session', {
      method: 'POST',
      credentials: 'include',
      headers: { 'Content-Type': 'application/json' },
      body: JSON.stringify({ v: 1, publicKey: b64u(pub) })
    });
    if (!r.ok) throw new Error('会话建立失败 HTTP ' + r.status + '：' + (await r.text()).slice(0, 160));
    var s = await r.json();
    if (s.v !== 1 || !s.sid || !s.expiresAt) throw new Error('会话响应异常');
    var serverPub = await crypto.subtle.importKey('raw', unb64u(s.publicKey), { name: 'ECDH', namedCurve: 'P-256' }, false, []);
    var secret = await crypto.subtle.deriveBits({ name: 'ECDH', public: serverPub }, kp.privateKey, 256);
    var base = await crypto.subtle.importKey('raw', secret, 'HKDF', false, ['deriveKey']);
    var key = await crypto.subtle.deriveKey({
      name: 'HKDF', hash: 'SHA-256',
      salt: unb64u(s.salt),
      info: enc.encode(INFO + ':' + s.sid)
    }, base, { name: 'AES-GCM', length: 256 }, false, ['decrypt']);
    sess = { sid: s.sid, key: key, expiresAt: s.expiresAt };
    return sess;
  }

  function aad(sid, rid, method, pathQuery, status, encoding) {
    return enc.encode(JSON.stringify([INFO, sid, rid, String(method).toUpperCase(), pathQuery, status, encoding]));
  }

  async function call(pathQuery, opts) {
    opts = opts || {};
    var method = (opts.method || 'GET').toUpperCase();
    var body = opts.body === undefined ? undefined : JSON.stringify(opts.body);
    for (var attempt = 0; attempt < 3; attempt++) {
      var s = await negotiate(attempt > 0);
      var rid = b64u(crypto.getRandomValues(new Uint8Array(16)));
      var headers = { 'Accept': 'application/json', 'X-LTX-Session': s.sid, 'X-LTX-Request': rid };
      if (body !== undefined) headers['Content-Type'] = 'application/json';
      var res = await fetch(pathQuery, { method: method, headers: headers, body: body, credentials: 'include' });
      var ct = (res.headers.get('content-type') || '').split(';')[0].trim().toLowerCase();
      if (res.status === 428 && attempt < 2) { sess = null; continue; }
      if (ct !== 'application/vnd.ltx.encrypted+json') {
        var txt = await res.text();
        throw new Error('HTTP ' + res.status + ' ' + pathQuery + '：' + txt.slice(0, 160));
      }
      var env = await res.json();
      if (env.v !== 1 || env.sid !== s.sid || env.rid !== rid) throw new Error('响应信封不匹配');
      var iv = unb64u(env.iv);
      var raw = unb64u(env.body);
      var tag = raw.slice(raw.length - 16);
      var data = raw.slice(0, raw.length - 16);
      var plain = await crypto.subtle.decrypt(
        { name: 'AES-GCM', iv: iv, additionalData: aad(s.sid, rid, method, pathQuery, res.status, env.encoding) },
        s.key, data
      );
      var bytes = new Uint8Array(plain);
      if (env.encoding === 'gzip') {
        var ds = new DecompressionStream('gzip');
        var out = await new Response(new Blob([bytes]).stream().pipeThrough(ds)).arrayBuffer();
        bytes = new Uint8Array(out);
      }
      var text = dec.decode(bytes);
      if (res.status < 200 || res.status >= 300) throw new Error('HTTP ' + res.status + '：' + text.slice(0, 160));
      return JSON.parse(text);
    }
    throw new Error('会话重试次数用尽');
  }

  window.__ltx = {
    __v: 1,
    ready: true,
    // 首页探测：返回列表数量，用于判断人机验证是否已通过
    probe: function () {
      return document.querySelectorAll('[data-code]').length;
    },
    // 拉一页作品（含元数据）
    fetchPage: async function (offset, limit) {
      var j = await call('/api/items/query', {
        method: 'POST',
        body: { status: 'all', metadata: true, offset: offset, limit: limit || 100 }
      });
      return JSON.stringify({
        total: j.total,
        offset: j.offset,
        limit: j.limit,
        metadataIncluded: j.metadataIncluded,
        updated_at: j.updated_at,
        statusCounts: j.statusCounts,
        actors: j.actors,
        actorTotals: j.actorTotals,
        genreTotals: j.genreTotals,
        genres: j.genres,
        makerCounts: j.makerCounts,
        avatars: j.avatars,
        items: j.items
      });
    }
  };
})();
