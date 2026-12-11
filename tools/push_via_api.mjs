// 通过 GitHub REST API 推送（github.com:443 的 git 传输被重置，api.github.com 可通）
// 用法: GITHUB_TOKEN=xxx node tools/push_via_api.mjs [owner] [repo]
import fs from 'node:fs';
import path from 'node:path';
import { execFileSync } from 'node:child_process';

const token = process.env.GITHUB_TOKEN;
if (!token) { console.error('缺少 GITHUB_TOKEN'); process.exit(1); }

const OWNER = process.argv[2] || 'hahajia';
const REPO = process.argv[3] || 'ltx-ios';
const BRANCH = process.env.BRANCH || 'main';
const API = 'https://api.github.com';

const repoRoot = path.resolve(process.cwd());

async function api(pathname, init = {}) {
  const res = await fetch(API + pathname, {
    ...init,
    headers: {
      Authorization: 'token ' + token,
      Accept: 'application/vnd.github+json',
      'User-Agent': 'LTX-Push',
      'Content-Type': 'application/json',
      ...(init.headers || {}),
    },
  });
  const text = await res.text();
  if (!res.ok) throw new Error(`${init.method || 'GET'} ${pathname} → ${res.status} ${text.slice(0, 300)}`);
  return text ? JSON.parse(text) : null;
}

function listFiles() {
  const out = execFileSync('git', ['ls-files', '-z'], { cwd: repoRoot, encoding: 'buffer' });
  const all = out.toString('utf8').split('\0').filter(Boolean);
  // .github/workflows 需要 token 带 workflow 权限，没有就先跳过
  const allowWorkflow = process.env.ALLOW_WORKFLOW === '1';
  const skipped = all.filter((f) => f.startsWith('.github/workflows/'));
  const keep = allowWorkflow ? all : all.filter((f) => !f.startsWith('.github/workflows/'));
  if (skipped.length) {
    console.log((allowWorkflow ? '包含' : '跳过（token 无 workflow 权限）') + '工作流:', skipped.join(', '));
  }
  return keep;
}

function lastCommitMessage() {
  try {
    return execFileSync('git', ['log', '-1', '--pretty=%B'], { cwd: repoRoot, encoding: 'utf8' }).trim();
  } catch {
    return 'LTX iOS 客户端';
  }
}

const parentSha = await ensureNotEmpty();
const files = listFiles();
console.log('待上传文件数:', files.length);

// 0) 空仓库不能直接建 blob：先用 Contents API 建一个初始提交
async function ensureNotEmpty() {
  try {
    await api(`/repos/${OWNER}/${REPO}/git/ref/heads/${BRANCH}`);
    return null;
  } catch {}
  const readme = fs.readFileSync(path.join(repoRoot, 'README.md'));
  const r = await api(`/repos/${OWNER}/${REPO}/contents/README.md`, {
    method: 'PUT',
    body: JSON.stringify({
      message: 'init',
      content: readme.toString('base64'),
    }),
  });
  console.log('初始提交:', r.commit.sha.slice(0, 10));
  return r.commit.sha;
}

// 1) 建 blob
const treeEntries = [];
for (const rel of files) {
  const abs = path.join(repoRoot, rel);
  const buf = fs.readFileSync(abs);
  const blob = await api(`/repos/${OWNER}/${REPO}/git/blobs`, {
    method: 'POST',
    body: JSON.stringify({ content: buf.toString('base64'), encoding: 'base64' }),
  });
  treeEntries.push({ path: rel, mode: '100644', type: 'blob', sha: blob.sha });
  process.stdout.write('.');
}
console.log('\nblob 完成');

// 2) 建 tree
const tree = await api(`/repos/${OWNER}/${REPO}/git/trees`, {
  method: 'POST',
  body: JSON.stringify({ tree: treeEntries }),
});
console.log('tree:', tree.sha.slice(0, 10));

// 3) 建 commit
const commit = await api(`/repos/${OWNER}/${REPO}/git/commits`, {
  method: 'POST',
  body: JSON.stringify({ message: lastCommitMessage(), tree: tree.sha, parents: parentSha ? [parentSha] : [] }),
});
console.log('commit:', commit.sha.slice(0, 10));

// 4) 建/更新分支引用
let refExists = true;
try {
  await api(`/repos/${OWNER}/${REPO}/git/ref/heads/${BRANCH}`);
} catch (e) {
  refExists = false;
}
if (refExists) {
  await api(`/repos/${OWNER}/${REPO}/git/refs/heads/${BRANCH}`, {
    method: 'PATCH',
    body: JSON.stringify({ sha: commit.sha, force: true }),
  });
  console.log('分支已更新');
} else {
  await api(`/repos/${OWNER}/${REPO}/git/refs`, {
    method: 'POST',
    body: JSON.stringify({ ref: `refs/heads/${BRANCH}`, sha: commit.sha }),
  });
  console.log('分支已创建');
}

const info = await api(`/repos/${OWNER}/${REPO}`);
console.log('完成 →', info.html_url, '默认分支:', info.default_branch);
