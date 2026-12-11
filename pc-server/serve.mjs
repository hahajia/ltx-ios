import zlib from 'node:zlib';
// LTX 局域网数据服务：把电脑端离线库（作品 + 封面 + 截图 + 字幕 + 头像）通过 HTTP 提供给 iPhone
// 用法: node serve.mjs [--port 8790] [--data <LTX目录>]
import http from 'node:http';
import fs from 'node:fs';
import path from 'node:path';
import os from 'node:os';
import { fileURLToPath } from 'node:url';

const HERE = path.dirname(fileURLToPath(import.meta.url));
const args = process.argv.slice(2);
const argOf = (k, d) => {
  const i = args.indexOf(k);
  return i >= 0 && args[i + 1] ? args[i + 1] : d;
};

const PORT = Number(argOf('--port', process.env.LTX_PORT || 8790));
const DATA_ROOT = path.resolve(argOf('--data', path.join(HERE, '..', '..', 'LTX')));

/** 作品数据可能放在 <LTX>/data 或 <LTX>/_work/data，取较新的那份 */
function pickDataDir(root) {
  const cands = [path.join(root, 'data'), path.join(root, '_work', 'data')];
  let best = cands[0];
  let bestTime = -1;
  for (const d of cands) {
    try {
      const t = fs.statSync(path.join(d, 'catalogue.json')).mtimeMs;
      if (t > bestTime) { bestTime = t; best = d; }
    } catch {}
  }
  return best;
}

const DATA_DIR = pickDataDir(DATA_ROOT);
const CATALOGUE = path.join(DATA_DIR, 'catalogue.json');
const META = path.join(DATA_DIR, 'meta.json');

const MIME = {
  '.json': 'application/json; charset=utf-8',
  '.jpg': 'image/jpeg', '.jpeg': 'image/jpeg', '.png': 'image/png', '.webp': 'image/webp',
  '.gif': 'image/gif', '.avif': 'image/avif',
  '.srt': 'text/plain; charset=utf-8', '.ass': 'text/plain; charset=utf-8', '.vtt': 'text/vtt; charset=utf-8',
  '.html': 'text/html; charset=utf-8',
};

function lanAddresses() {
  const out = [];
  for (const list of Object.values(os.networkInterfaces())) {
    for (const ni of list || []) {
      if (ni.family === 'IPv4' && !ni.internal) out.push(ni.address);
    }
  }
  return out;
}

/** 目录只扫一次：code -> 文件名 */
function scanDir(dir) {
  const map = new Map();
  const p = path.join(DATA_ROOT, dir);
  if (!fs.existsSync(p)) return map;
  for (const f of fs.readdirSync(p)) {
    const ext = path.extname(f);
    if (!ext) continue;
    const key = f.slice(0, f.length - ext.length);
    if (!map.has(key)) map.set(key, f);
  }
  return map;
}

/** 头像：avatars/_index.tsv  name -> 文件名 */
function scanAvatars() {
  const map = new Map();
  const idx = path.join(DATA_ROOT, 'avatars', '_index.tsv');
  if (!fs.existsSync(idx)) return map;
  for (const line of fs.readFileSync(idx, 'utf8').split(/\r?\n/)) {
    const [n, f] = line.split('\t');
    if (n && f) map.set(n.trim(), f.trim());
  }
  return map;
}

let cache = { stamp: 0, host: '', body: null };

function catalogueStamp() {
  let s = 0;
  for (const f of [CATALOGUE, META]) {
    try { s = Math.max(s, fs.statSync(f).mtimeMs); } catch {}
  }
  return s;
}

function buildCatalogue(host) {
  const stamp = catalogueStamp();
  if (cache.body && cache.host === host && cache.stamp === stamp) return cache.body;

  const cat = JSON.parse(fs.readFileSync(CATALOGUE, 'utf8'));
  let meta = null;
  try { meta = JSON.parse(fs.readFileSync(META, 'utf8')); } catch {}

  const images = scanDir('images');
  const shots = scanDir('shots');
  const subs = scanDir('subs');
  const avatars = scanAvatars();

  const url = (dir, file) => `http://${host}/${dir}/${encodeURIComponent(file)}`;

  const items = (cat.items || []).map((it) => {
    const o = Object.assign({}, it);
    const imgName = images.get(it.code);
    o.cover = imgName ? url('images', imgName) : '';
    const shotName = shots.get(it.code);
    if (shotName) o.shot = url('shots', shotName); else delete o.shot;
    const subName = subs.get(it.code);
    if (subName) o.subtitle = url('subs', subName); else delete o.subtitle;
    return o;
  });

  const avatarsOut = {};
  if (meta && meta.avatars) {
    for (const name of Object.keys(meta.avatars)) {
      const f = avatars.get(name);
      if (f) avatarsOut[name] = url('avatars', f);
    }
  }

  // 站点的 *Counts 是 [["名字",数量],…] 数组，App 端按字典解，这里统一转成字典
  if (meta) {
    const toDict = (v) => {
      if (Array.isArray(v)) {
        const o = {};
        for (const p of v) if (Array.isArray(p) && p.length >= 2) o[String(p[0])] = Number(p[1]) || 0;
        return o;
      }
      return v && typeof v === 'object' ? v : {};
    };
    meta.makerCounts = toDict(meta.makerCounts);
    meta.actorCounts = toDict(meta.actorCounts);
    meta.genreCounts = toDict(meta.genreCounts);
    meta.typeCounts = toDict(meta.typeCounts);
  }

  const payload = {
    updated_at: cat.updated_at || (meta && meta.updated_at) || null,
    total: cat.total || (meta && meta.total) || items.length,
    meta: meta ? Object.assign({}, meta, { avatars: avatarsOut }) : null,
    items,
  };
  cache = { stamp, host, body: JSON.stringify(payload) };
  return cache.body;
}

function send(res, code, body, type = 'application/json; charset=utf-8') {
  res.writeHead(code, {
    'Content-Type': type,
    'Access-Control-Allow-Origin': '*',
    'Cache-Control': 'no-store',
  });
  res.end(body);
}

const DIRS = new Set(['images', 'shots', 'subs', 'avatars']);

function serveFile(res, sub) {
  let rel;
  try { rel = decodeURIComponent(sub); } catch { return send(res, 400, '{"error":"bad path"}'); }
  const slash = rel.indexOf('/');
  if (slash < 0) return send(res, 404, '{"error":"not found"}');
  const dir = rel.slice(0, slash);
  const name = rel.slice(slash + 1);
  if (!DIRS.has(dir) || !name || name.includes('/') || name.includes('\\') || name.includes('..')) {
    return send(res, 404, '{"error":"not found"}');
  }
  const file = path.join(DATA_ROOT, dir, name);
  if (!fs.existsSync(file) || !fs.statSync(file).isFile()) return send(res, 404, '{"error":"not found"}');
  const stat = fs.statSync(file);
  res.writeHead(200, {
    'Content-Type': MIME[path.extname(file).toLowerCase()] || 'application/octet-stream',
    'Content-Length': stat.size,
    'Access-Control-Allow-Origin': '*',
    'Cache-Control': 'public, max-age=604800',
  });
  fs.createReadStream(file).pipe(res);
}

function sendJSON(req, res, obj) {
  const body = Buffer.from(JSON.stringify(obj));
  const accept = String(req.headers['accept-encoding'] || '');
  const headers = {
    'Content-Type': 'application/json; charset=utf-8',
    'Access-Control-Allow-Origin': '*',
    'Cache-Control': 'no-store',
  };
  if (body.length > 65536 && /\bgzip\b/.test(accept)) {
    const gz = zlib.gzipSync(body, { level: 6 });
    headers['Content-Encoding'] = 'gzip';
    headers['Content-Length'] = gz.length;
    res.writeHead(200, headers);
    return res.end(gz);
  }
  headers['Content-Length'] = body.length;
  res.writeHead(200, headers);
  return res.end(body);
}
function tarHeader(name, size, mtimeMs) {
  const buf = Buffer.alloc(512, 0);
  buf.write(name.slice(0, 100), 0, 100, 'utf8');
  buf.write('0000644\0', 100, 'ascii');
  buf.write('0000000\0', 108, 'ascii');
  buf.write('0000000\0', 116, 'ascii');
  buf.write(size.toString(8).padStart(11, '0') + '\0', 124, 'ascii');
  const mt = Math.max(0, Math.floor(mtimeMs / 1000));
  buf.write(mt.toString(8).padStart(11, '0') + '\0', 136, 'ascii');
  buf.write('        ', 148, 'ascii');
  buf.write('0', 156, 'ascii');
  buf.write('ustar\0', 257, 'ascii');
  buf.write('00', 263, 'ascii');
  let sum = 0;
  for (let i = 0; i < 512; i++) sum += buf[i];
  buf.write(sum.toString(8).padStart(6, '0') + '\0 ', 148, 'ascii');
  return buf;
}
const server = http.createServer((req, res) => {
  const hostHeader = req.headers.host || `127.0.0.1:${PORT}`;
  const host = hostHeader.replace(/:\d+$/, '') + ':' + ACTIVE_PORT;
  const url = new URL(req.url, `http://${host}`);

  try {
    if (url.pathname === '/') {
      const html = `<!doctype html><meta charset="utf-8"><title>LTX 局域网服务</title>
<style>body{font:15px/1.8 -apple-system,"PingFang SC",sans-serif;background:#0f1013;color:#e8e8ec;padding:28px}
code{background:#1c1e24;padding:2px 6px;border-radius:5px}a{color:#ff5c7a}</style>
<h2>LTX 局域网数据服务</h2>
<p>运行中。请在 iPhone 的 LTX App → 设置 → 局域网导入 里填：<br><code>http://${host}</code></p>
<p><a href="/api/status">/api/status</a> · <a href="/api/catalogue">/api/catalogue</a></p>
<p>数据目录：<code>${DATA_ROOT}</code></p>`;
      return send(res, 200, html, 'text/html; charset=utf-8');
    }

    if (url.pathname === '/api/status') {
      const cat = JSON.parse(fs.readFileSync(CATALOGUE, 'utf8'));
      let meta = null;
      try { meta = JSON.parse(fs.readFileSync(META, 'utf8')); } catch {}
      return send(res, 200, JSON.stringify({
        ok: true,
        items: (cat.items || []).length,
        total: cat.total || (meta && meta.total) || 0,
        updated_at: cat.updated_at || (meta && meta.updated_at) || null,
        images: scanDir('images').size,
        shots: scanDir('shots').size,
        host,
      }));
    }

    if (url.pathname === '/api/manifest') {
      // 离线包清单：catalogue.json + 各类媒体文件（相对路径、大小）
      const want = (url.searchParams.get('kinds') || 'images,subs,avatars').split(',');
      const files = [];
      const push = (dir, list) => {
        for (const [key, name] of list) {
          files.push({ path: dir + '/' + name, code: key, size: fs.statSync(path.join(DATA_ROOT, dir, name)).size });
        }
      };
      if (want.includes('images')) push('images', scanDir('images'));
      if (want.includes('shots')) push('shots', scanDir('shots'));
      if (want.includes('subs')) push('subs', scanDir('subs'));
      if (want.includes('avatars')) push('avatars', scanDir('avatars'));
      return sendJSON(req, res, {
        generated_at: Date.now(),
        host,
        counts: {
          images: scanDir('images').size,
          shots: scanDir('shots').size,
          subs: scanDir('subs').size,
          avatars: scanDir('avatars').size,
        },
        files,
      });
    }

    // 分包清单：/api/packs?kinds=images,shots → 每 500 个文件一包
    if (url.pathname === '/api/packs') {
      const kinds = (url.searchParams.get('kinds') || 'images').split(',');
      const per = Math.min(2000, Math.max(20, Number(url.searchParams.get('per') || 100)));
      const chunks = [];
      for (const g of kinds) {
        if (!['images', 'shots', 'subs', 'avatars'].includes(g)) continue;
        const names = [...scanDir(g).values()].sort();
        for (let i = 0; i < names.length; i += per) {
          const slice = names.slice(i, i + per);
          let bytes = 0;
          for (const n of slice) { try { bytes += fs.statSync(path.join(DATA_ROOT, g, n)).size; } catch {} }
          chunks.push({ group: g, index: Math.floor(i / per), count: slice.length, bytes });
        }
      }
      const body = JSON.stringify({ host, total: chunks.length, chunks });
      res.writeHead(200, {
        'Content-Type': 'application/json; charset=utf-8',
        'Content-Length': Buffer.byteLength(body),
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'no-store',
      });
      return res.end(body);
    }

    // 分包下载：/packchunk/images/3.tar
    if (url.pathname.startsWith('/packchunk/')) {
      const m = /^\/packchunk\/([a-z]+)\/(\d+)\/(\d+)\.tar$/.exec(url.pathname);
      if (!m || !['images', 'shots', 'subs', 'avatars'].includes(m[1])) {
        return send(res, 404, '{"error":"bad chunk"}');
      }
      const group = m[1];
      const per = Math.min(2000, Math.max(20, Number(m[2])));
      const idx = Number(m[3]);
      const names = [...scanDir(group).values()].sort();
      const slice = names.slice(idx * per, idx * per + per);
      if (!slice.length) return send(res, 404, '{"error":"no chunk"}');
      res.writeHead(200, {
        'Content-Type': 'application/x-tar',
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'no-store',
      });
      (async () => {
        try {
          for (const name of slice) {
            const fp = path.join(DATA_ROOT, group, name);
            let st;
            try { st = fs.statSync(fp); } catch { continue; }
            res.write(tarHeader(group + '/' + name, st.size, st.mtimeMs));
            const rs = fs.createReadStream(fp);
            for await (const chunk of rs) {
              if (!res.write(chunk)) await new Promise((r) => res.once('drain', r));
            }
            const pad = (512 - (st.size % 512)) % 512;
            if (pad) res.write(Buffer.alloc(pad));
          }
          res.end(Buffer.alloc(1024));
        } catch { try { res.destroy(); } catch {} }
      })();
      return;
    }

    // 整包下载：/pack/images.tar /pack/shots.tar /pack/subs.tar /pack/avatars.tar
    if (url.pathname.startsWith('/pack/') && url.pathname.endsWith('.tar')) {
      const group = url.pathname.slice(6, -4);
      if (!['images', 'shots', 'subs', 'avatars'].includes(group)) {
        return send(res, 404, '{"error":"bad group"}');
      }
      const map = scanDir(group);
      res.writeHead(200, {
        'Content-Type': 'application/x-tar',
        'Access-Control-Allow-Origin': '*',
        'Cache-Control': 'no-store',
      });
      (async () => {
        try {
          for (const [key, name] of map) {
            const fp = path.join(DATA_ROOT, group, name);
            let st;
            try { st = fs.statSync(fp); } catch { continue; }
            res.write(tarHeader(group + '/' + name, st.size, st.mtimeMs));
            const rs = fs.createReadStream(fp);
            for await (const chunk of rs) {
              if (!res.write(chunk)) await new Promise((r) => res.once('drain', r));
            }
            const pad = (512 - (st.size % 512)) % 512;
            if (pad) res.write(Buffer.alloc(pad));
          }
          res.end(Buffer.alloc(1024));
        } catch (e) {
          try { res.destroy(); } catch {}
        }
      })();
      return;
    }

    if (url.pathname === '/api/catalogue') {
      const obj = JSON.parse(buildCatalogue(host));
      return sendJSON(req, res, obj);
    }

    if (url.pathname.startsWith('/images/') || url.pathname.startsWith('/shots/') ||
        url.pathname.startsWith('/subs/') || url.pathname.startsWith('/avatars/')) {
      return serveFile(res, url.pathname.slice(1));
    }

    send(res, 404, '{"error":"not found"}');
  } catch (e) {
    send(res, 500, JSON.stringify({ error: String((e && e.message) || e) }));
  }
});

let ACTIVE_PORT = 0;
let bannerPrinted = false;

function banner(port) {
  const ips = lanAddresses();
  console.log('');
  console.log('==============================================');
  console.log(' LTX 局域网数据服务已启动');
  console.log(' 数据目录：' + DATA_ROOT);
  console.log(' 作品数据：' + DATA_DIR);
  for (const ip of ips) console.log(' 手机填这个地址：http://' + ip + ':' + port);
  if (!ips.length) console.log(' （没找到局域网 IP，请先连上 Wi-Fi）');
  console.log('');
  console.log(' 手机和电脑要在同一个 Wi-Fi；关掉本窗口即停止。');
  console.log('==============================================');
  console.log('');
}

function tryListen(port, left) {
  if (left <= 0) {
    console.error('端口都被占用，无法启动。');
    process.exit(1);
  }
  const onError = (e) => {
    server.removeListener('error', onError);
    if (e && e.code === 'EADDRINUSE') {
      console.log('端口 ' + port + ' 已被占用，换 ' + (port + 1) + ' 再试…');
      tryListen(port + 1, left - 1);
    } else if (e && e.code === 'EACCES') {
      console.error('没有权限监听端口 ' + port + '，换 ' + (port + 1) + ' 再试…');
      tryListen(port + 1, left - 1);
    } else {
      console.error('服务启动失败：' + (e && e.message));
      process.exit(1);
    }
  };
  server.once('error', onError);
  server.listen(port, '0.0.0.0', () => {
    server.removeListener('error', onError);
    // 以实际绑定到的端口为准（重试时回调可能被多次触发）
    const actual = (server.address() || {}).port || port;
    if (ACTIVE_PORT !== 0 && ACTIVE_PORT === actual) return;
    ACTIVE_PORT = actual;
    if (bannerPrinted) return;
    bannerPrinted = true;
    banner(actual);
  });
}

tryListen(PORT, 20);