// API uçtan uca testi: gerçek HTTP üzerinden. Varsayılan bellek içi PGlite;
// TEST_DATABASE_URL (boş bir veritabanı) verilirse standart PostgreSQL bağlantısı sınanır.
import assert from 'node:assert/strict';
import { randomUUID } from 'node:crypto';

delete process.env.DATABASE_URL;
delete process.env.POSTGRES_URL;
if (process.env.TEST_DATABASE_URL) process.env.DATABASE_URL = process.env.TEST_DATABASE_URL;
process.env.ADMIN_EMAIL = 'Admin@Example.com';
process.env.ADMIN_PASSWORD = 'yonetici-sifre-1';
process.env.PGLITE_DIR = ''; // bellek içi
process.env.JWT_SECRET = 'test';
const { start } = await import('./dev.mjs');
const server = await start(0);
const base = `http://localhost:${server.address().port}/api`;

async function call(method, path, body, token) {
  const r = await fetch(base + path, {
    method,
    headers: { 'content-type': 'application/json', ...(token ? { authorization: `Bearer ${token}` } : {}) },
    body: body ? JSON.stringify(body) : undefined,
  });
  return { status: r.status, body: await r.json() };
}
let n = 0;
const step = (name) => console.log(`ok ${++n} - ${name}`);

try {
  let r = await call('GET', '/health');
  assert.equal(r.status, 200); assert.equal(r.body.db, 'up'); step('health');

  r = await call('POST', '/v1/auth/register', { email: 'admin@example.com', password: 'sifre12345' });
  assert.equal(r.status, 409);
  r = await call('POST', '/v1/auth/login', { email: 'admin@example.com', password: 'yonetici-sifre-1' });
  assert.equal(r.status, 200); assert.equal(r.body.user.isAdmin, true);
  const admin = r.body.token; step('yönetici ortam değişkeninden gelir');

  r = await call('POST', '/v1/auth/register', { email: 'saha@example.com', password: 'sifre12345', name: 'Saha' });
  assert.equal(r.body.user.isAdmin, false);
  const field = r.body.token; step('ilk kayıt olan yönetici olmaz');

  assert.equal((await call('POST', '/v1/auth/register', { email: 'saha@example.com', password: 'sifre12345' })).status, 409);
  assert.equal((await call('POST', '/v1/auth/register', { email: 'x@example.com', password: 'kisa' })).status, 400);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'saha@example.com', password: 'yanlis' })).status, 401);
  assert.equal((await call('POST', '/v1/auth/login', { email: 'saha@example.com', password: 'sifre12345' })).status, 200);
  assert.equal((await call('GET', '/v1/me')).status, 401);
  assert.equal((await call('GET', '/v1/me', null, admin + 'x')).status, 401);
  step('kimlik doğrulama denetimleri');

  r = await call('GET', '/v1/me', null, admin);
  const ws = r.body.workspaces[0].id;
  assert.equal(r.body.workspaces[0].role, 'owner'); step('kişisel çalışma alanı');

  // senkron: oluştur
  const pid = randomUUID();
  const proj = (name, at, extra = {}) => ({ id: pid, name, updatedAt: at, data: { flow: 20, els: [{ type: 'pipe', len: 5 }] }, ...extra });
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: 0, changes: [proj('Hat 1', 1000)] }, admin);
  assert.equal(r.status, 200); assert.equal(r.body.changes.length, 1);
  assert.equal(r.body.changes[0].data.els[0].len, 5);
  const rev1 = r.body.rev; assert.ok(rev1 > 0); step('senkron: gönder + al');

  r = await call('POST', '/v1/sync', { workspaceId: ws, since: rev1, changes: [] }, admin);
  assert.equal(r.body.changes.length, 0); assert.equal(r.body.rev, rev1); step('senkron: değişiklik yoksa boş');

  // üye değilken erişim yok
  assert.equal((await call('POST', '/v1/sync', { workspaceId: ws, since: 0, changes: [] }, field)).status, 403);
  // izleyici ekle
  assert.equal((await call('POST', `/v1/workspaces/${ws}/members`, { email: 'yok@example.com', role: 'viewer' }, admin)).status, 404);
  assert.equal((await call('POST', `/v1/workspaces/${ws}/members`, { email: 'saha@example.com', role: 'viewer' }, admin)).status, 200);
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: 0, changes: [] }, field);
  assert.equal(r.status, 200); assert.equal(r.body.changes[0].name, 'Hat 1'); assert.equal(r.body.role, 'viewer');
  assert.equal((await call('POST', '/v1/sync', { workspaceId: ws, since: 0, changes: [proj('Saha düzenledi', 2000)] }, field)).status, 403);
  assert.equal((await call('POST', `/v1/workspaces/${ws}/members`, { email: 'admin@example.com', role: 'viewer' }, field)).status, 403);
  step('yetki: izleyici okur, yazamaz, üye yönetemez');

  // düzenleyici yap
  await call('POST', `/v1/workspaces/${ws}/members`, { email: 'saha@example.com', role: 'editor' }, admin);
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: rev1, changes: [proj('Saha düzenledi', 2000)] }, field);
  assert.equal(r.status, 200); assert.equal(r.body.changes[0].updatedBy, 'saha@example.com');
  const rev2 = r.body.rev; assert.ok(rev2 > rev1); step('yetki: düzenleyici yazar');

  // eski tarihli (offline kalmış) değişiklik sunucudakini ezmez
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: rev1, changes: [proj('Eski', 1500)] }, admin);
  assert.equal(r.body.changes[0].name, 'Saha düzenledi'); step('çakışma: son düzenleyen kazanır');

  // silme yayılır
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: rev2, changes: [proj('Saha düzenledi', 3000, { deleted: true })] }, admin);
  assert.equal(r.body.changes[0].deleted, true);
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: rev2, changes: [] }, field);
  assert.equal(r.body.changes[0].deleted, true); step('silme diğer cihaza yayılır');

  // modül yükü (ext) korunur: network projesi, başka üye geri okur
  const nid = randomUUID();
  const ext = { nodes: [{ id: 'J1', elev: 12.5, demand: 0.002 }], links: [{ id: 'P1', from: 'R1', to: 'J1', d: 0.1 }], opts: { hl: 'H-W', units: { flow: 'L/s' } } };
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: 0, changes: [{ id: nid, name: 'Şebeke', updatedAt: 4000, data: { module: 'network', notes: '', ext } }] }, admin);
  assert.equal(r.status, 200);
  const revN = r.body.rev;
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: 0, changes: [] }, field);
  const got = r.body.changes.find((c) => c.id === nid);
  assert.ok(got); assert.equal(got.data.module, 'network'); assert.deepEqual(got.data.ext, ext);
  r = await call('POST', '/v1/sync', { workspaceId: ws, since: revN, changes: [{ id: nid, name: 'Şebeke', updatedAt: 5000, deleted: true, data: {} }] }, field);
  assert.equal(r.status, 200);
  r = await call('GET', '/v1/admin/logs?action=project.', null, admin);
  assert.ok(r.body.logs.some((l) => l.entity_id === nid || JSON.stringify(l).includes('network')));
  step('modül yükü (ext) senkronda korunur, diğer üye okur');

  // son sahip korunur
  r = await call('GET', `/v1/workspaces/${ws}/members`, null, admin);
  const adminId = r.body.members.find((m) => m.role === 'owner').id;
  assert.equal((await call('DELETE', `/v1/workspaces/${ws}/members/${adminId}`, null, admin)).status, 409);
  const fieldId = r.body.members.find((m) => m.role === 'editor').id;
  assert.equal((await call('DELETE', `/v1/workspaces/${ws}/members/${fieldId}`, null, admin)).status, 200);
  step('üye çıkarma, son sahip korunur');

  // yönetim
  assert.equal((await call('GET', '/v1/admin/overview', null, field)).status, 403);
  r = await call('GET', '/v1/admin/overview', null, admin);
  assert.equal(r.body.counts.users, 2); assert.equal(r.body.counts.projects, 0);
  r = await call('GET', '/v1/admin/users', null, admin);
  assert.equal(r.body.users.length, 2);
  assert.equal((await call('PATCH', `/v1/admin/users/${adminId}`, { isAdmin: false }, admin)).status, 409);
  assert.equal((await call('PATCH', `/v1/admin/users/${fieldId}`, { disabled: true }, admin)).status, 200);
  assert.equal((await call('GET', '/v1/me', null, field)).status, 403);
  r = await call('GET', '/v1/admin/logs?action=auth.', null, admin);
  assert.ok(r.body.logs.some((l) => l.action === 'auth.login_failed'));
  r = await call('GET', '/v1/admin/workspaces', null, admin);
  assert.equal(r.body.workspaces.length, 2);
  step('yönetim: özet, kullanıcı, kayıt, devre dışı bırakma');

  // hesap silme
  const del = (password, token) => call('POST', '/v1/me/delete', { password }, token);
  const mk = async (email) => (await call('POST', '/v1/auth/register', { email, name: 'Geçici', password: 'gecici-sifre-1' })).body.token;
  const tmp = await mk('gecici@example.com');
  assert.equal((await del('yanlis', tmp)).body.error, 'wrong_password');
  assert.equal((await del('x', null)).status, 401);
  const tmpWs = (await call('GET', '/v1/me', null, tmp)).body.workspaces[0].id;
  const other = await mk('ortak@example.com');
  await call('POST', `/v1/workspaces/${tmpWs}/members`, { email: 'ortak@example.com', role: 'editor' }, tmp);
  assert.equal((await del('gecici-sifre-1', tmp)).body.error, 'last_owner');
  await call('POST', `/v1/workspaces/${tmpWs}/members`, { email: 'ortak@example.com', role: 'owner' }, tmp);
  assert.equal((await del('gecici-sifre-1', tmp)).status, 200);
  assert.equal((await call('GET', '/v1/me', null, tmp)).status, 401);
  assert.ok((await call('GET', '/v1/me', null, other)).body.workspaces.some((w) => w.id === tmpWs));
  assert.equal((await del('gecici-sifre-1', other)).status, 200);
  r = await call('GET', '/v1/admin/workspaces', null, admin);
  assert.equal(r.body.workspaces.length, 2);
  r = await call('GET', '/v1/admin/logs', null, admin);
  assert.ok(!/gecici@|ortak@/.test(JSON.stringify(r.body)));
  step('hesap silme: şifre, sahiplik, alanlar ve kayıt temizliği');

  // yeniden başlatma: yeni şifre geçerli, eski şifre ve eski jeton geçersiz
  if (process.env.DATABASE_URL) {
    process.env.ADMIN_PASSWORD = 'yonetici-sifre-2';
    const { default: fresh } = await import('../server/app.js?yeniden');
    server.removeAllListeners('request');
    server.on('request', fresh);
    const login = (password) => call('POST', '/v1/auth/login', { email: 'admin@example.com', password });
    assert.equal((await login('yonetici-sifre-1')).status, 401);
    r = await login('yonetici-sifre-2');
    assert.equal(r.body.user.isAdmin, true);
    assert.equal((await call('GET', '/v1/me', null, admin)).status, 401);
    assert.equal((await call('GET', '/v1/me', null, r.body.token)).status, 200);
    step('şifre değişince eski oturum kapanır');
  }

  console.log(`\n${n} adım geçti`);
} finally {
  server.close();
}
