import fs from 'node:fs';
const m = JSON.parse(fs.readFileSync('C:/Users/Administrator/Desktop/LTX/data/meta.json','utf8'));
const shape = (v) => {
  if (Array.isArray(v)) return 'array(' + v.length + ')  e.g. ' + JSON.stringify(v[0]).slice(0,60);
  if (v && typeof v === 'object') return 'object(' + Object.keys(v).length + ')  e.g. ' + JSON.stringify(Object.entries(v)[0]).slice(0,60);
  return typeof v + ' -> ' + String(v).slice(0,40);
};
for (const k of Object.keys(m)) console.log(k.padEnd(16), shape(m[k]));
process.exit(0);
