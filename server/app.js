// Walculator API — /api/health ve /api/v1/*
import crypto from 'node:crypto';
import { db } from './db.js';

const VERSION = '0.1.0';
const TOKEN_DAYS = 30;
const ROLES = ['owner', 'editor', 'viewer'];
const UUID = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;
const started = Date.now();

class HttpError extends Error {
  constructor(status, code) {
    super(code);
    this.status = status;
    this.code = code;
  }
}
const fail = (status, code) => {
  throw new HttpError(status, code);
};

// ---------- kimlik ----------

let devSecret;
function secret() {
  const s = process.env.JWT_SECRET;
  if (s) return s;
  if (process.env.VERCEL) throw new Error('JWT_SECRET tanımlı değil');
  // Sabit bir geliştirme anahtarı yok: kaynak açık olduğu için herkes jeton üretebilirdi.
  return (devSecret ??= crypto.randomBytes(48).toString('base64url'));
}

const b64 = (v) => Buffer.from(v).toString('base64url');

// Jeton şifre özetine bağlıdır: şifre değişince eski oturumlar geçersiz olur.
const passMark = (u) => crypto.createHash('sha256').update(u.pass_hash).digest('base64url').slice(0, 16);

function signToken(u) {
  const body = b64(JSON.stringify({ sub: u.id, pm: passMark(u), exp: Math.floor(Date.now() / 1000) + TOKEN_DAYS * 86400 }));
  const head = b64(JSON.stringify({ alg: 'HS256', typ: 'JWT' }));
  const sig = crypto.createHmac('sha256', secret()).update(`${head}.${body}`).digest('base64url');
  return `${head}.${body}.${sig}`;
}

function verifyToken(token) {
  const [head, body, sig] = String(token).split('.');
  if (!head || !body || !sig) return null;
  const good = crypto.createHmac('sha256', secret()).update(`${head}.${body}`).digest();
  const given = Buffer.from(sig, 'base64url');
  if (good.length !== given.length || !crypto.timingSafeEqual(good, given)) return null;
  try {
    const p = JSON.parse(Buffer.from(body, 'base64url').toString());
    return p.exp > Date.now() / 1000 ? p : null;
  } catch {
    return null;
  }
}

const scrypt = (pass, salt) =>
  new Promise((res, rej) => crypto.scrypt(pass, salt, 32, (e, k) => (e ? rej(e) : res(k))));

async function hashPassword(pass) {
  const salt = crypto.randomBytes(16);
  return `${salt.toString('hex')}:${(await scrypt(pass, salt)).toString('hex')}`;
}

async function checkPassword(pass, stored) {
  const [salt, hash] = String(stored).split(':');
  if (!salt || !hash) return false;
  const k = await scrypt(pass, Buffer.from(salt, 'hex'));
  const h = Buffer.from(hash, 'hex');
  return k.length === h.length && crypto.timingSafeEqual(k, h);
}

// ---------- yardımcılar ----------

async function readBody(req) {
  if (req.body !== undefined) {
    if (typeof req.body === 'string') return req.body ? JSON.parse(req.body) : {};
    return req.body ?? {};
  }
  const chunks = [];
  let size = 0;
  for await (const c of req) {
    size += c.length;
    if (size > 4_000_000) fail(413, 'too_large');
    chunks.push(c);
  }
  if (!chunks.length) return {};
  try {
    return JSON.parse(Buffer.concat(chunks).toString('utf8'));
  } catch {
    fail(400, 'bad_json');
  }
}

const userOut = (u) => ({ id: u.id, email: u.email, name: u.name, isAdmin: u.is_admin });

async function log(q, ctx, action, entity, entityId, meta) {
  try {
    await q(
      `insert into logs (user_id, user_email, action, entity, entity_id, meta, ip)
       values ($1,$2,$3,$4,$5,$6::jsonb,$7)`,
      [ctx.user?.id ?? null, ctx.user?.email ?? meta?.email ?? null, action, entity ?? null,
        entityId ?? null, meta ? JSON.stringify(meta) : null, ctx.ip],
    );
  } catch (e) {
    console.error('log error', e);
  }
}

async function requireUser(q, ctx) {
  const m = /^Bearer (.+)$/.exec(ctx.req.headers.authorization || '');
  const t = m && verifyToken(m[1]);
  if (!t) fail(401, 'unauthorized');
  const [u] = await q(`select * from users where id = $1`, [t.sub]);
  if (!u || t.pm !== passMark(u)) fail(401, 'unauthorized');
  if (u.disabled) fail(403, 'disabled');
  ctx.user = u;
  return u;
}

async function requireAdmin(q, ctx) {
  const u = await requireUser(q, ctx);
  if (!u.is_admin) fail(403, 'forbidden');
  return u;
}

async function roleIn(q, wsId, userId) {
  if (!UUID.test(String(wsId))) fail(400, 'bad_workspace');
  const [m] = await q(`select role from members where workspace_id = $1 and user_id = $2`, [wsId, userId]);
  return m?.role ?? null;
}

const myWorkspaces = (q, userId) =>
  q(
    `select w.id, w.name, m.role from workspaces w
     join members m on m.workspace_id = w.id
     where m.user_id = $1 order by (w.created_by = m.user_id) desc, w.created_at`,
    [userId],
  );

async function personalWorkspace(q, u) {
  const wsId = crypto.randomUUID();
  await q(`insert into workspaces (id, name, created_by) values ($1,$2,$3)`, [
    wsId, u.name || u.email.split('@')[0], u.id,
  ]);
  await q(`insert into members (workspace_id, user_id, role) values ($1,$2,'owner')`, [wsId, u.id]);
}

// ---------- sistem yöneticisi ----------

/**
 * ADMIN_EMAIL / ADMIN_PASSWORD ile tanımlı yöneticiyi her başlangıçta veritabanıyla eşitler.
 * Hesap yoksa açar; varsa yetkisini ve şifresini ortam değişkenine göre düzeltir.
 */
async function ensureAdmin(q) {
  const email = (process.env.ADMIN_EMAIL || '').trim().toLowerCase();
  const pass = process.env.ADMIN_PASSWORD || '';
  if (!email && !pass) return;
  if (!/^\S+@\S+\.\S+$/.test(email) || pass.length < 12 || pass.length > 200) {
    console.error('Yönetici tanımlanmadı: ADMIN_EMAIL geçerli, ADMIN_PASSWORD 12-200 karakter olmalı');
    return;
  }
  const [u] = await q(`select * from users where email = $1`, [email]);
  if (!u) {
    const [made] = await q(
      `insert into users (id, email, pass_hash, is_admin) values ($1,$2,$3,true)
       on conflict (email) do nothing returning *`,
      [crypto.randomUUID(), email, await hashPassword(pass)],
    );
    if (made) await personalWorkspace(q, made); // yoksa aynı anda açılan başka bir örnek oluşturmuştur
    return;
  }
  const same = await checkPassword(pass, u.pass_hash);
  if (same && u.is_admin && !u.disabled) return;
  await q(`update users set is_admin = true, disabled = false, pass_hash = $2 where id = $1`, [
    u.id, same ? u.pass_hash : await hashPassword(pass),
  ]);
}

let adminReady;
async function boot() {
  const q = await db();
  await (adminReady ??= ensureAdmin(q).catch((e) => {
    adminReady = undefined;
    throw e;
  }));
  return q;
}

// ---------- uç noktalar ----------

const routes = [];
const route = (method, pattern, handler) => {
  const keys = [];
  const re = new RegExp(
    '^' + pattern.replace(/:(\w+)/g, (_, k) => (keys.push(k), '([^/]+)')) + '$',
  );
  routes.push({ method, re, keys, handler });
};

// Veritabanı açılmasa da yanıt verir; eksik ayarın yalnız adını söyler.
async function health() {
  const t0 = Date.now();
  let dbOk = true;
  try {
    await (await boot())('select 1');
  } catch (e) {
    console.error('health', e);
    dbOk = false;
  }
  const env = process.env;
  const missing = [
    !env.DATABASE_URL && !env.POSTGRES_URL && 'DATABASE_URL',
    !env.JWT_SECRET && 'JWT_SECRET',
  ].filter(Boolean);
  return {
    ok: dbOk && !(env.VERCEL && missing.length),
    db: dbOk ? 'up' : 'down',
    missing,
    dbLatencyMs: Date.now() - t0,
    version: VERSION,
    commit: (process.env.VERCEL_GIT_COMMIT_SHA || '').slice(0, 7) || null,
    region: process.env.VERCEL_REGION || 'local',
    node: process.version,
    uptimeSec: Math.round((Date.now() - started) / 1000),
    time: new Date().toISOString(),
  };
}

route('POST', '/v1/auth/register', async (q, ctx) => {
  const b = await readBody(ctx.req);
  const email = String(b.email || '').trim().toLowerCase();
  const name = String(b.name || '').trim().slice(0, 80);
  const pass = String(b.password || '');
  if (!/^\S+@\S+\.\S+$/.test(email) || email.length > 200) fail(400, 'invalid_email');
  if (pass.length < 8 || pass.length > 200) fail(400, 'weak_password');
  const [exists] = await q(`select 1 as x from users where email = $1`, [email]);
  if (exists) fail(409, 'email_taken');
  const id = crypto.randomUUID();
  // Kayıtla yönetici olunmaz; yönetici ortam değişkeninden gelir (ensureAdmin).
  const [u] = await q(
    `insert into users (id, email, name, pass_hash, last_login_at)
     values ($1,$2,$3,$4, now()) returning *`,
    [id, email, name, await hashPassword(pass)],
  );
  await personalWorkspace(q, u);
  ctx.user = u;
  await log(q, ctx, 'auth.register', 'user', id);
  return { token: signToken(u), user: userOut(u) };
});

route('POST', '/v1/auth/login', async (q, ctx) => {
  const b = await readBody(ctx.req);
  const email = String(b.email || '').trim().toLowerCase();
  const [u] = await q(`select * from users where email = $1`, [email]);
  if (!u || !(await checkPassword(String(b.password || ''), u.pass_hash))) {
    await log(q, ctx, 'auth.login_failed', 'user', u?.id, { email });
    fail(401, 'invalid_credentials');
  }
  if (u.disabled) fail(403, 'disabled');
  await q(`update users set last_login_at = now() where id = $1`, [u.id]);
  ctx.user = u;
  await log(q, ctx, 'auth.login', 'user', u.id);
  return { token: signToken(u), user: userOut(u) };
});

route('GET', '/v1/me', async (q, ctx) => {
  const u = await requireUser(q, ctx);
  return { user: userOut(u), workspaces: await myWorkspaces(q, u.id) };
});

// Hesabı ve yalnız bu kullanıcıya ait çalışma alanlarını kalıcı siler. Şifre yeniden istenir.
route('POST', '/v1/me/delete', async (q, ctx) => {
  const u = await requireUser(q, ctx);
  const b = await readBody(ctx.req);
  if (!(await checkPassword(String(b.password || ''), u.pass_hash))) fail(403, 'wrong_password');
  const owned = await q(
    `select m.workspace_id as id,
            (select count(*)::int from members x where x.workspace_id = m.workspace_id) as people,
            (select count(*)::int from members x where x.workspace_id = m.workspace_id and x.role = 'owner') as owners
     from members m where m.user_id = $1 and m.role = 'owner'`, [u.id]);
  // Başkalarının çalıştığı bir alan sahipsiz kalamaz.
  if (owned.some((w) => w.people > 1 && w.owners === 1)) fail(409, 'last_owner');
  if (u.is_admin) {
    const [{ admins, users }] = await q(
      `select count(*) filter (where is_admin)::int as admins, count(*)::int as users from users`);
    if (admins === 1 && users > 1) fail(409, 'last_admin');
  }
  for (const w of owned) if (w.people === 1) await q(`delete from workspaces where id = $1`, [w.id]);
  await q(`delete from users where id = $1`, [u.id]);
  // Kayıtlarda kişisel veri bırakılmaz.
  await q(
    `update logs set user_id = null, user_email = null, ip = null, meta = null
     where user_id = $1 or user_email = $2 or meta->>'email' = $2`, [u.id, u.email]);
  ctx.user = null;
  await log(q, ctx, 'auth.delete_account', 'user');
  return { ok: true };
});

route('POST', '/v1/workspaces', async (q, ctx) => {
  const u = await requireUser(q, ctx);
  const b = await readBody(ctx.req);
  const name = String(b.name || '').trim().slice(0, 80);
  if (!name) fail(400, 'invalid_name');
  const id = crypto.randomUUID();
  await q(`insert into workspaces (id, name, created_by) values ($1,$2,$3)`, [id, name, u.id]);
  await q(`insert into members (workspace_id, user_id, role) values ($1,$2,'owner')`, [id, u.id]);
  await log(q, ctx, 'workspace.create', 'workspace', id, { name });
  return { id, name, role: 'owner' };
});

// Üyeleri sistem yöneticisi veya alan sahibi yönetir.
async function canManage(q, ctx, wsId) {
  const u = await requireUser(q, ctx);
  const role = await roleIn(q, wsId, u.id);
  if (!u.is_admin && !role) fail(404, 'not_found');
  return { u, role, manage: u.is_admin || role === 'owner' };
}

route('GET', '/v1/workspaces/:id/members', async (q, ctx, { id }) => {
  await canManage(q, ctx, id);
  const members = await q(
    `select u.id, u.email, u.name, m.role from members m join users u on u.id = m.user_id
     where m.workspace_id = $1 order by m.created_at`,
    [id],
  );
  return { members };
});

route('POST', '/v1/workspaces/:id/members', async (q, ctx, { id }) => {
  const { manage } = await canManage(q, ctx, id);
  if (!manage) fail(403, 'forbidden');
  const b = await readBody(ctx.req);
  const email = String(b.email || '').trim().toLowerCase();
  if (!ROLES.includes(b.role)) fail(400, 'invalid_role');
  const [target] = await q(`select id from users where email = $1`, [email]);
  if (!target) fail(404, 'user_not_found');
  if (b.role !== 'owner') await assertNotLastOwner(q, id, target.id);
  await q(
    `insert into members (workspace_id, user_id, role) values ($1,$2,$3)
     on conflict (workspace_id, user_id) do update set role = excluded.role`,
    [id, target.id, b.role],
  );
  await log(q, ctx, 'member.set', 'workspace', id, { email, role: b.role });
  return { ok: true };
});

route('DELETE', '/v1/workspaces/:id/members/:userId', async (q, ctx, { id, userId }) => {
  const { manage } = await canManage(q, ctx, id);
  if (!manage) fail(403, 'forbidden');
  if (!UUID.test(userId)) fail(400, 'bad_user');
  await assertNotLastOwner(q, id, userId);
  await q(`delete from members where workspace_id = $1 and user_id = $2`, [id, userId]);
  await log(q, ctx, 'member.remove', 'workspace', id, { userId });
  return { ok: true };
});

async function assertNotLastOwner(q, wsId, userId) {
  const owners = await q(`select user_id from members where workspace_id = $1 and role = 'owner'`, [wsId]);
  if (owners.length === 1 && owners[0].user_id === userId) fail(409, 'last_owner');
}

// Offline-first senkron: istemci bekleyen değişiklikleri yollar, `since` sonrası
// sunucu değişikliklerini alır. Çakışmada en son düzenlenen (updatedAt) kazanır.
route('POST', '/v1/sync', async (q, ctx) => {
  const u = await requireUser(q, ctx);
  const b = await readBody(ctx.req);
  const wsId = b.workspaceId;
  const role = await roleIn(q, wsId, u.id);
  if (!role) fail(403, 'forbidden');
  const changes = Array.isArray(b.changes) ? b.changes : [];
  if (changes.length > 500) fail(413, 'too_many');
  if (changes.length && role === 'viewer') fail(403, 'forbidden');
  const since = Number(b.since) || 0;

  for (const c of changes) {
    if (!UUID.test(String(c.id))) continue;
    const at = Math.round(Number(c.updatedAt)) || Date.now();
    const data = JSON.stringify(c.data ?? {});
    if (data.length > 1_000_000) continue;
    const name = String(c.name || '').slice(0, 200);
    const deleted = c.deleted === true;
    const module = String(c.data?.module || 'friction').slice(0, 40);
    const [ex] = await q(`select workspace_id, client_updated_at from projects where id = $1`, [c.id]);
    if (!ex) {
      await q(
        `insert into projects (id, workspace_id, name, module, data, client_updated_at, rev, deleted, updated_by)
         values ($1,$2,$3,$4,$5::jsonb,$6, nextval('rev_seq'), $7, $8)`,
        [c.id, wsId, name, module, data, at, deleted, u.id],
      );
      await log(q, ctx, deleted ? 'project.delete' : 'project.create', 'project', c.id, { name, module });
    } else if (ex.workspace_id === wsId && at >= Number(ex.client_updated_at)) {
      // modül, veriden gelir; silme kaydında veri boş olabileceği için eski modül korunur
      await q(
        `update projects set name = $2, data = $3::jsonb, client_updated_at = $4,
           rev = nextval('rev_seq'), deleted = $5, updated_by = $6, updated_at = now(),
           module = case when $5 and $7::text is null then module else coalesce($7::text, module) end
         where id = $1`,
        [c.id, name, data, at, deleted, u.id, c.data?.module ? module : null],
      );
      await log(q, ctx, deleted ? 'project.delete' : 'project.update', 'project', c.id, { name, module });
    }
  }

  const rows = await q(
    `select p.id, p.name, p.data, p.client_updated_at, p.rev, p.deleted, us.email as updated_by
     from projects p left join users us on us.id = p.updated_by
     where p.workspace_id = $1 and p.rev > $2 order by p.rev limit 1000`,
    [wsId, since],
  );
  return {
    rev: rows.length ? Number(rows[rows.length - 1].rev) : since,
    role,
    changes: rows.map((r) => ({
      id: r.id,
      name: r.name,
      data: r.data, // silinen kayıt da verisiyle gider: diğer cihazların çöp kutusunda geri yüklenebilir
      updatedAt: Number(r.client_updated_at),
      deleted: r.deleted,
      updatedBy: r.updated_by || '',
    })),
  };
});

// ---------- yönetim paneli ----------

route('GET', '/v1/admin/overview', async (q, ctx) => {
  await requireAdmin(q, ctx);
  const t0 = Date.now();
  const [c] = await q(
    `select (select count(*)::int from users) as users,
            (select count(*)::int from users where disabled) as disabled_users,
            (select count(*)::int from users where last_login_at > now() - interval '7 days') as active_users,
            (select count(*)::int from workspaces) as workspaces,
            (select count(*)::int from projects where not deleted) as projects,
            (select count(*)::int from logs where ts > now() - interval '24 hours') as logs_24h,
            (select count(*)::int from logs where action = 'auth.login_failed' and ts > now() - interval '24 hours') as failed_logins_24h`,
  );
  const dbLatencyMs = Date.now() - t0;
  const activity = await q(
    `select to_char(date_trunc('day', ts), 'YYYY-MM-DD') as day, count(*)::int as n
     from logs where action like 'project.%' and ts > now() - interval '14 days'
     group by 1 order by 1`,
  );
  return { counts: c, dbLatencyMs, activity };
});

route('GET', '/v1/admin/users', async (q, ctx) => {
  await requireAdmin(q, ctx);
  const users = await q(
    `select u.id, u.email, u.name, u.is_admin, u.disabled, u.created_at, u.last_login_at,
            (select count(*)::int from members m where m.user_id = u.id) as workspaces
     from users u order by u.created_at desc limit 500`,
  );
  return { users };
});

route('PATCH', '/v1/admin/users/:id', async (q, ctx, { id }) => {
  const me = await requireAdmin(q, ctx);
  if (!UUID.test(id)) fail(400, 'bad_user');
  const b = await readBody(ctx.req);
  if (id === me.id && (b.isAdmin === false || b.disabled === true)) fail(409, 'cannot_demote_self');
  const [u] = await q(
    `update users set is_admin = coalesce($2, is_admin), disabled = coalesce($3, disabled)
     where id = $1 returning id, email, is_admin, disabled`,
    [id, typeof b.isAdmin === 'boolean' ? b.isAdmin : null, typeof b.disabled === 'boolean' ? b.disabled : null],
  );
  if (!u) fail(404, 'not_found');
  await log(q, ctx, 'user.update', 'user', id, { email: u.email, isAdmin: u.is_admin, disabled: u.disabled });
  return { user: u };
});

route('GET', '/v1/admin/workspaces', async (q, ctx) => {
  await requireAdmin(q, ctx);
  const workspaces = await q(
    `select w.id, w.name, w.created_at,
            (select count(*)::int from members m where m.workspace_id = w.id) as members,
            (select count(*)::int from projects p where p.workspace_id = w.id and not p.deleted) as projects
     from workspaces w order by w.created_at desc limit 500`,
  );
  return { workspaces };
});

route('GET', '/v1/admin/logs', async (q, ctx) => {
  await requireAdmin(q, ctx);
  const sp = ctx.url.searchParams;
  const limit = Math.min(Math.max(Number(sp.get('limit')) || 100, 1), 500);
  const before = Number(sp.get('before')) || null;
  const action = sp.get('action') || null;
  const logs = await q(
    `select id, ts, user_email, action, entity, entity_id, meta, ip from logs
     where ($1::bigint is null or id < $1::bigint) and ($2::text is null or action like $2::text || '%')
     order by id desc limit ${limit}`,
    [before, action],
  );
  return { logs: logs.map((l) => ({ ...l, id: Number(l.id) })) };
});

// ---------- giriş noktası ----------

/** Destek sayfası. Uygulama ve site /donate?from=app|site adresine bağlanır. */
const donateUrl = () => process.env.DONATE_URL || 'https://kreosus.com/yesil/';

export default async function handler(req, res) {
  const url = new URL(req.url, 'http://localhost');
  if (/^(\/api)?\/donate\/?$/.test(url.pathname)) {
    const from = url.searchParams.get('from');
    console.log(`donate from=${from === 'app' || from === 'site' ? from : 'other'}`);
    res.writeHead(302, { location: donateUrl(), 'cache-control': 'no-store' });
    return res.end();
  }
  const path = url.pathname.replace(/^\/api/, '').replace(/\/+$/, '') || '/';
  res.setHeader('access-control-allow-origin', '*');
  res.setHeader('access-control-allow-headers', 'authorization, content-type');
  res.setHeader('access-control-allow-methods', 'GET, POST, PATCH, DELETE, OPTIONS');
  res.setHeader('cache-control', 'no-store');
  if (req.method === 'OPTIONS') {
    res.statusCode = 204;
    return res.end();
  }
  const send = (status, body) => {
    res.statusCode = status;
    res.setHeader('content-type', 'application/json; charset=utf-8');
    res.end(JSON.stringify(body));
  };
  const ctx = {
    req,
    url,
    user: null,
    ip: String(req.headers['x-forwarded-for'] || req.socket?.remoteAddress || '').split(',')[0].trim(),
  };
  try {
    if (req.method === 'GET' && path === '/health') return send(200, await health());
    for (const r of routes) {
      if (r.method !== req.method) continue;
      const m = r.re.exec(path);
      if (!m) continue;
      const params = Object.fromEntries(r.keys.map((k, i) => [k, decodeURIComponent(m[i + 1])]));
      return send(200, await r.handler(await boot(), ctx, params));
    }
    send(404, { error: 'not_found' });
  } catch (e) {
    if (e instanceof HttpError) return send(e.status, { error: e.code });
    console.error(e);
    send(500, { error: 'server_error' });
  }
}
