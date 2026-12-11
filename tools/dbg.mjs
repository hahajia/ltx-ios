const token = process.env.GITHUB_TOKEN;
const API='https://api.github.com';
async function api(p, init={}) {
  const res = await fetch(API+p, { ...init, headers: { Authorization:'token '+token, Accept:'application/vnd.github+json','User-Agent':'LTX','Content-Type':'application/json', ...(init.headers||{}) } });
  const text = await res.text();
  return { status: res.status, text };
}
// 最小 tree
let r = await api('/repos/hahajia/ltx-ios/git/trees', { method:'POST', body: JSON.stringify({ tree: [{path:'a.txt', mode:'100644', type:'blob', content:'hi'}] }) });
console.log('inline tree:', r.status, r.text.slice(0,200));

// 用 sha 的 tree
const blob = await api('/repos/hahajia/ltx-ios/git/blobs', { method:'POST', body: JSON.stringify({content: Buffer.from('hello').toString('base64'), encoding:'base64'}) });
const bj = JSON.parse(blob.text);
console.log('blob:', blob.status, bj.sha.slice(0,10));
r = await api('/repos/hahajia/ltx-ios/git/trees', { method:'POST', body: JSON.stringify({ tree: [{path:'b.txt', mode:'100644', type:'blob', sha: bj.sha}] }) });
console.log('sha tree:', r.status, r.text.slice(0,300));
process.exit(0);
