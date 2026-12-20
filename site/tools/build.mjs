// Writes site/index.html (English), site/tr/index.html (Turkish) and the demo's data from real engine runs:
//   node walc/site/tools/build.mjs
import { mkdirSync, writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { makeData } from './data.mjs';
import { head } from './head.mjs';
import { page } from './page.mjs';

const site = join(dirname(fileURLToPath(import.meta.url)), '..');
const data = await makeData();
for (const [lang, dir] of [['en', site], ['tr', join(site, 'tr')]]) {
  mkdirSync(dir, { recursive: true });
  const html = page(data, head, lang);
  writeFileSync(join(dir, 'index.html'), html);
  console.log(`${lang}: ${(html.length / 1024).toFixed(0)} KiB`);
}
