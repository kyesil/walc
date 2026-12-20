// Dağıtım çıktısını üretir: dist/ (site/ tanıtım sayfası) + dist/app/ (Flutter web) + dist/panel/ (yönetim paneli).
// Vercel'de Flutter kurulu olmadığından kararlı sürüm .flutter/ altına indirilir.
import { execSync } from 'node:child_process';
import { cpSync, existsSync, mkdirSync, rmSync } from 'node:fs';
import { dirname, join } from 'node:path';
import { fileURLToPath } from 'node:url';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const run = (cmd, cwd = root) => execSync(cmd, { cwd, stdio: 'inherit' });
const has = (cmd) => {
  try {
    execSync(`${cmd} --version`, { stdio: 'ignore' });
    return true;
  } catch {
    return false;
  }
};

let flutter = 'flutter';
if (!has('flutter')) {
  const sdk = join(root, '.flutter');
  if (!existsSync(sdk)) {
    run(`git clone https://github.com/flutter/flutter.git --depth 1 -b stable "${sdk}"`);
  }
  flutter = `"${join(sdk, 'bin', 'flutter')}"`;
  run(`${flutter} config --no-analytics`);
}

if (!process.argv.includes('--skip-flutter')) {
  run(`${flutter} build web --release --base-href /app/`, join(root, 'app'));
}

const dist = join(root, 'dist');
rmSync(dist, { recursive: true, force: true });
mkdirSync(dist, { recursive: true });
// Tanıtım sayfası kökte, uygulama /app/ altında.
const site = join(root, 'site');
const skip = new Set(['.taste-skill', '.gitignore', 'shots', 'tools', join('assets', 'shots')].map((n) => join(site, n)));
cpSync(site, dist, { recursive: true, filter: (p) => !skip.has(p) });
cpSync(join(root, 'app', 'build', 'web'), join(dist, 'app'), { recursive: true });
cpSync(join(root, 'panel'), join(dist, 'panel'), { recursive: true });
console.log('dist/ hazır');
