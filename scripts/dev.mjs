// Yerel sunucu: dist/ statik + /api (gömülü PGlite veya DATABASE_URL).
// .env varsa okunur.
// Kullanım: npm run build && npm run dev   →  http://localhost:3000
import { createReadStream, existsSync, statSync } from 'node:fs';
import { createServer } from 'node:http';
import { dirname, extname, join, normalize } from 'node:path';
import { fileURLToPath } from 'node:url';
import handler from '../server/app.js';

const root = join(dirname(fileURLToPath(import.meta.url)), '..');
const dist = join(root, 'dist');
process.env.PGLITE_DIR ??= join(root, '.pgdata');
const types = {
  '.html': 'text/html; charset=utf-8', '.js': 'text/javascript', '.mjs': 'text/javascript',
  '.css': 'text/css', '.json': 'application/json', '.wasm': 'application/wasm',
  '.png': 'image/png', '.svg': 'image/svg+xml', '.ico': 'image/x-icon',
  '.ttf': 'font/ttf', '.otf': 'font/otf', '.bin': 'application/octet-stream',
};

export function start(port = Number(process.env.PORT) || 3000) {
  const server = createServer((req, res) => {
    const path = decodeURIComponent(new URL(req.url, 'http://x').pathname);
    if (path === '/donate' || path === '/api' || path.startsWith('/api/')) return handler(req, res);
    // panel kaynakları dist yerine doğrudan panel/ klasöründen (derlemesiz düzenleme)
    const base = path.startsWith('/panel') ? root : dist;
    let file = normalize(join(base, path));
    if (!file.startsWith(base)) return res.writeHead(403).end();
    if (existsSync(file) && statSync(file).isDirectory()) file = join(file, 'index.html');
    if (!existsSync(file)) return res.writeHead(404).end('not found');
    res.writeHead(200, { 'content-type': types[extname(file)] || 'application/octet-stream' });
    createReadStream(file).pipe(res);
  });
  return new Promise((ok) => server.listen(port, () => ok(server)));
}

if (process.argv[1] === fileURLToPath(import.meta.url)) {
  if (existsSync(join(root, '.env'))) process.loadEnvFile(join(root, '.env'));
  const s = await start();
  console.log(`Walculator: http://localhost:${s.address().port}  (panel: /panel/, api: /api/health)`);
}
