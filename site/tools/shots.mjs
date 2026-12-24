// One command for every app screenshot on the page (needs Flutter, Node and ffmpeg on PATH):
//   node walc/site/tools/shots.mjs              render, then convert
//   node walc/site/tools/shots.mjs --convert    only convert the PNGs already in site/shots/raw
// 1. runs app/test/site_shots_test.dart with SITE_SHOTS=site/shots/raw (real pages, real engine)
// 2. converts the PNGs the page uses to WebP in site/assets/screens
import { execFile, spawn } from 'node:child_process';
import { existsSync, mkdirSync, readdirSync, rmSync, statSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';
import { promisify } from 'node:util';

const site = join(dirname(fileURLToPath(import.meta.url)), '..');
const raw = join(site, 'shots', 'raw');
const out = join(site, 'assets', 'screens');

if (!process.argv.includes('--convert')) {
  rmSync(raw, { recursive: true, force: true });
  mkdirSync(raw, { recursive: true });
  // flutter run, not flutter test: the test command forces block-drawing test fonts
  const ok = await new Promise((resolve) => {
    let log = '';
    const p = spawn('flutter run --show-test-device -d flutter-tester test/site_shots_test.dart', {
      cwd: join(site, '..', 'app'), shell: true, detached: process.platform !== 'win32', stdio: ['ignore', 'pipe', 'pipe'],
      env: { ...process.env, SITE_SHOTS: raw.replaceAll('\\', '/') },
    });
    const ended = /All tests passed!|Some tests failed|\[E\]|Failed to|Error:/;
    let stopping = false;
    for (const s of [p.stdout, p.stderr]) s.on('data', (d) => {
      log += d;
      process.stdout.write(d);
      // flutter run can stay attached after the last test: stop the process tree started here
      if (stopping || !ended.test(log)) return;
      stopping = true;
      setTimeout(() => {
        if (p.exitCode !== null) return;
        if (process.platform === 'win32') spawn('taskkill', ['/PID', String(p.pid), '/T', '/F'], { stdio: 'ignore' });
        else process.kill(-p.pid);
      }, 3000);
    });
    p.on('close', () => resolve(log.includes('All tests passed!')));
  });
  if (!ok) {
    console.error('screenshots failed: the page keeps the pictures it has');
    process.exit(1);
  }
}
const pngs = existsSync(raw) ? readdirSync(raw).filter((f) => f.endsWith('.png')) : [];
if (!pngs.length) { console.error(`no PNG in ${raw}`); process.exit(1); }
mkdirSync(out, { recursive: true });

const run = promisify(execFile);
const webp = ['-c:v', 'libwebp', '-quality', '84', '-compression_level', '6'];
// phone screens at 740 px: twice their width on a phone
const jobs = pngs.filter((f) => !/^(report|db|convert|tank)-/.test(f)).map((f) => [f, f.replace('.png', '.webp'), f.includes('-phone-') ? ['-vf', 'scale=740:-2'] : f.startsWith('drawing-') ? ['-vf', 'scale=1300:-2'] : []]);
// the hero's phone screen on a desktop (-m) and on a phone (-s)
for (const f of pngs.filter((x) => /^(friction|network|pump)-phone-/.test(x))) {
  jobs.push([f, f.replace('.png', '-m.webp'), ['-vf', 'scale=520:-2']], [f, f.replace('.png', '-s.webp'), ['-vf', 'scale=300:-2']]);
}
// pieces for the hero and the cards: [screen, name, x, y, width, height] in app pixels (1280 x 800)
const pieces = [
  ['friction', 'hero-line', 348, 60, 566, 560], ['report', 'hero-line-result', 16, 72, 388, 122],
  ['network', 'hero-net', 190, 170, 600, 460], ['network', 'hero-net-result', 868, 174, 308, 156],
  ['pump', 'hero-pump', 720, 72, 544, 500], ['pump', 'hero-pump-result', 720, 644, 544, 102],
  ['report', 'card-report', 730, 100, 520, 460], ['db', 'card-db', 0, 50, 440, 460], ['convert', 'card-convert', 270, 64, 620, 460],
];
for (const lang of ['tr', 'en']) for (const theme of ['light', 'dark']) {
  for (const [screen, name, x, y, w, h] of pieces) {
    const crop = `crop=${[w, h, x, y].map((n) => Math.round(n * 1.5)).join(':')}`;
    jobs.push([`${screen}-desk-${lang}-${theme}.png`, `${name}-${lang}-${theme}.webp`, ['-vf', crop]]);
    if (name.startsWith('hero-')) jobs.push([`${screen}-desk-${lang}-${theme}.png`, `${name}-${lang}-${theme}-s.webp`, ['-vf', `${crop},scale=${name.endsWith('-result') ? 300 : 460}:-2`]]);
  }
}
let bytes = 0;
const total = jobs.length;
const wanted = new Set(jobs.map((j) => j[1]));
await Promise.all(Array.from({ length: 4 }, async () => {
  for (let j = jobs.shift(); j; j = jobs.shift()) {
    const to = join(out, j[1]);
    await run('ffmpeg', ['-v', 'error', '-y', '-i', join(raw, j[0]), ...j[2], ...webp, to]);
    bytes += statSync(to).size;
  }
}));
for (const f of readdirSync(out)) if (f.endsWith('.webp') && !wanted.has(f)) rmSync(join(out, f));
// the README's two pictures (not part of the published page: scripts/build.mjs skips the folder)
const readme = join(site, 'assets', 'shots');
mkdirSync(readme, { recursive: true });
for (const s of ['friction', 'network']) {
  await run('ffmpeg', ['-v', 'error', '-y', '-i', join(raw, `${s}-desk-en-light.png`), '-vf', 'scale=1280:-1', join(readme, `en-${s}.png`)]);
}
console.log(`${total} pictures, ${(bytes / 1024).toFixed(0)} KiB in site/assets/screens; 2 for the README in site/assets/shots`);
