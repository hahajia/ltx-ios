// 用与 Swift 版 TarUnpacker 完全相同的解析逻辑，验证分包 tar 能被正确解开
import fs from 'node:fs';
import path from 'node:path';

const tarPath = process.argv[2];
const outDir = process.argv[3];
const buf = fs.readFileSync(tarPath);

function field(d, start, len) {
  const bytes = [];
  for (let i = start; i < start + len; i++) {
    const b = d[i];
    if (b === 0) break;
    if (b === 0x20 && bytes.length === 0) continue;
    bytes.push(b);
  }
  return Buffer.from(bytes).toString('utf8');
}

let offset = 0;
let count = 0;
const total = buf.length;
fs.mkdirSync(outDir, { recursive: true });

while (offset + 512 <= total) {
  const header = buf.subarray(offset, offset + 512);
  if (header.every((b) => b === 0)) break;
  const name = field(buf, offset, 100);
  const sizeStr = field(buf, offset + 124, 12).trim();
  const size = parseInt(sizeStr, 8) || 0;
  const type = buf[offset + 156];
  const pad = (512 - (size % 512)) % 512;
  offset += 512;

  if (type === 0x35 || type === 0x78 || type === 0x67 || name.length === 0) {
    offset += size + pad;
    continue;
  }
  if (offset + size > total) {
    console.log('TRUNCATED at', name);
    break;
  }
  const dest = path.join(outDir, name);
  fs.mkdirSync(path.dirname(dest), { recursive: true });
  fs.writeFileSync(dest, buf.subarray(offset, offset + size));
  offset += size + pad;
  count++;
}

console.log('解析出文件数:', count);
