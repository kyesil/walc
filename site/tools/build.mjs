// Writes site/index.html and the demo's data from real engine runs:
//   node walc/site/tools/build.mjs
import { writeFileSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { makeData } from './data.mjs';
import { head } from './head.mjs';
import { page } from './page.mjs';

const site = join(dirname(fileURLToPath(import.meta.url)), '..');
const html = page(await makeData(), head);
writeFileSync(join(site, 'index.html'), html);
console.log(`site/index.html ${(html.length / 1024).toFixed(0)} KiB`);
