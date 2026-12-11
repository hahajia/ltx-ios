import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';
const token=process.env.GITHUB_TOKEN, API='https://api.github.com';
async function api(p, init={}){const res=await fetch(API+p,{...init,headers:{Authorization:'token '+token,Accept:'application/vnd.github+json','User-Agent':'LTX','Content-Type':'application/json',...(init.headers||{})}});const t=await res.text();return {status:res.status,text:t};}
const files = execFileSync('git',['ls-files','-z'],{encoding:'buffer'}).toString('utf8').split('\0').filter(Boolean);
const entries=[];
for (const rel of files){const buf=fs.readFileSync(rel);const r=await api('/repos/hahajia/ltx-ios/git/blobs',{method:'POST',body:JSON.stringify({content:buf.toString('base64'),encoding:'base64'})});entries.push({path:rel,mode:'100644',type:'blob',sha:JSON.parse(r.text).sha});}
console.log('blobs', entries.length);
async function tryN(n){
  const body=JSON.stringify({tree:entries.slice(0,n)});
  const r=await api('/repos/hahajia/ltx-ios/git/trees',{method:'POST',body});
  const last = entries[n-1]?.path ?? '-';
  console.log('n='+n, r.status, r.status===201?'ok':r.text.slice(0,120), '| last:', last);
  return r.status;
}
for (const n of [1,2,4,8,12,16,20,24,25]) await tryN(n);
process.exit(0);
