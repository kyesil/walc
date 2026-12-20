// Veritabanı katmanı.
// Üretim: herhangi bir PostgreSQL sunucusu, standart protokolle (pg) — DATABASE_URL veya POSTGRES_URL.
// Yerel geliştirme: DATABASE_URL yoksa gömülü PGlite (kurulum gerektirmez).

const SCHEMA = [
  `create table if not exists users (
     id uuid primary key,
     email text unique not null,
     name text not null default '',
     pass_hash text not null,
     is_admin boolean not null default false,
     disabled boolean not null default false,
     created_at timestamptz not null default now(),
     last_login_at timestamptz)`,
  `create table if not exists workspaces (
     id uuid primary key,
     name text not null,
     created_by uuid,
     created_at timestamptz not null default now())`,
  `create table if not exists members (
     workspace_id uuid not null references workspaces(id) on delete cascade,
     user_id uuid not null references users(id) on delete cascade,
     role text not null check (role in ('owner','editor','viewer')),
     created_at timestamptz not null default now(),
     primary key (workspace_id, user_id))`,
  `create sequence if not exists rev_seq`,
  `create table if not exists projects (
     id uuid primary key,
     workspace_id uuid not null references workspaces(id) on delete cascade,
     name text not null default '',
     module text not null default 'friction',
     data jsonb not null default '{}',
     client_updated_at bigint not null default 0,
     rev bigint not null,
     deleted boolean not null default false,
     updated_by uuid,
     updated_at timestamptz not null default now())`,
  `create index if not exists projects_ws_rev on projects (workspace_id, rev)`,
  `create table if not exists logs (
     id bigserial primary key,
     ts timestamptz not null default now(),
     user_id uuid,
     user_email text,
     action text not null,
     entity text,
     entity_id text,
     meta jsonb,
     ip text)`,
  `create index if not exists logs_ts on logs (ts desc)`,
  `create table if not exists schema_meta (version int primary key, applied_at timestamptz not null default now())`,
  `insert into schema_meta (version) values (1) on conflict do nothing`,
];

let ready;

/** q(text, params) -> rows */
export function db() {
  ready ??= init().catch((e) => {
    ready = undefined;
    throw e;
  });
  return ready;
}

async function init() {
  const url = process.env.DATABASE_URL || process.env.POSTGRES_URL;
  let q;
  let setup = async () => { for (const s of SCHEMA) await q(s); };
  if (url) {
    const { default: pg } = await import('pg');
    const pool = new pg.Pool({
      // pg, sslmode=require için sertifikayı zaten doğrular; adını açıkça koymak uyarıyı önler.
      connectionString: url.replace(/([?&]sslmode=)require(?=&|$)/, '$1verify-full'),
      max: 5,
      idleTimeoutMillis: 10_000,
      connectionTimeoutMillis: 10_000,
    });
    // Boştaki bağlantı koparsa süreç düşmesin; havuz sonraki istekte yenisini açar.
    pool.on('error', (e) => console.error('db pool', e.message));
    q = async (text, params = []) => (await pool.query(text, params)).rows;
    // Tek çağrıda giden deyimler tek işlemdir; kilit, aynı anda açılan iki örneği sıraya sokar.
    setup = () => pool.query(['select pg_advisory_xact_lock(7461)', ...SCHEMA].join(';\n'));
  } else {
    if (process.env.VERCEL) throw new Error('DATABASE_URL tanımlı değil');
    const mod = '@electric-sql/pglite'; // yalnızca yerelde; paketlemeye girmesin
    const { PGlite } = await import(mod);
    const pg = new PGlite(process.env.PGLITE_DIR || undefined);
    q = async (text, params = []) => (await pg.query(text, params)).rows;
  }
  // Şema bir kez kurulur; sonraki soğuk başlangıçlar tek sorguyla geçer.
  const [m] = await q(`select to_regclass('schema_meta') as t`);
  if (!m?.t) await setup();
  return q;
}
