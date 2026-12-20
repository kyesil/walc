// Walculator yönetim paneli — bağımlılıksız tek sayfa uygulama.
const TR = (navigator.language || 'en').toLowerCase().startsWith('tr');
document.documentElement.lang = TR ? 'tr' : 'en';
const t = (tr, en) => (TR ? tr : en);
const $app = document.getElementById('app');
const esc = (v) =>
  String(v ?? '').replace(/[&<>"']/g, (c) => ({ '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;' })[c]);
const fmtDate = (v) =>
  v ? new Date(v).toLocaleString(TR ? 'tr-TR' : 'en-GB', { dateStyle: 'medium', timeStyle: 'short' }) : '—';

const state = { token: localStorage.getItem('walc_panel_token'), me: null, workspaces: [] };

const ERRORS = {
  invalid_credentials: t('E-posta veya şifre hatalı', 'Wrong email or password'),
  forbidden: t('Bu işlem için yetkiniz yok', 'You are not allowed to do this'),
  disabled: t('Hesap devre dışı', 'Account is disabled'),
  user_not_found: t('Bu e-posta ile kayıtlı kullanıcı yok. Önce uygulamadan kayıt olmalı.', 'No user with this email. They must register in the app first.'),
  last_owner: t('Çalışma alanının son sahibi çıkarılamaz', 'The last owner of a workspace cannot be removed'),
  cannot_demote_self: t('Kendi yöneticiliğinizi kaldıramazsınız', 'You cannot demote or disable yourself'),
  network: t('Sunucuya ulaşılamadı', 'Cannot reach the server'),
};
const errText = (e) => ERRORS[e.code] || `${t('Hata', 'Error')}: ${e.code || e.message}`;

async function api(method, path, body) {
  let r;
  try {
    r = await fetch('/api' + path, {
      method,
      headers: {
        'content-type': 'application/json',
        ...(state.token ? { authorization: `Bearer ${state.token}` } : {}),
      },
      body: body ? JSON.stringify(body) : undefined,
    });
  } catch {
    throw Object.assign(new Error('network'), { code: 'network' });
  }
  const j = await r.json().catch(() => ({}));
  if (r.status === 401 && state.token && !path.startsWith('/v1/auth')) {
    logout();
    throw Object.assign(new Error('unauthorized'), { code: 'unauthorized' });
  }
  if (!r.ok) throw Object.assign(new Error(j.error), { code: j.error || `http_${r.status}` });
  return j;
}

function toast(msg) {
  document.querySelector('.toast')?.remove();
  const el = Object.assign(document.createElement('div'), { className: 'toast', textContent: msg });
  el.setAttribute('role', 'status');
  document.body.append(el);
  setTimeout(() => el.remove(), 3500);
}

function logout() {
  localStorage.removeItem('walc_panel_token');
  state.token = null;
  state.me = null;
  render();
}

const icon = (d) =>
  `<svg viewBox="0 0 24 24" fill="none" stroke="currentColor" stroke-width="2" stroke-linecap="round" stroke-linejoin="round" aria-hidden="true">${d}</svg>`;
const ICONS = {
  overview: icon('<rect x="3" y="3" width="7" height="9"/><rect x="14" y="3" width="7" height="5"/><rect x="14" y="12" width="7" height="9"/><rect x="3" y="16" width="7" height="5"/>'),
  users: icon('<path d="M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2"/><circle cx="9" cy="7" r="4"/><path d="M22 21v-2a4 4 0 0 0-3-3.87M16 3.13a4 4 0 0 1 0 7.75"/>'),
  workspaces: icon('<path d="M3 7a2 2 0 0 1 2-2h4l2 3h8a2 2 0 0 1 2 2v8a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2z"/>'),
  logs: icon('<path d="M4 6h16M4 12h16M4 18h10"/>'),
  health: icon('<path d="M22 12h-4l-3 9L9 3l-3 9H2"/>'),
  out: icon('<path d="M9 21H5a2 2 0 0 1-2-2V5a2 2 0 0 1 2-2h4M16 17l5-5-5-5M21 12H9"/>'),
};

const PAGES = [
  { id: 'overview', admin: true, label: t('Genel bakış', 'Overview') },
  { id: 'users', admin: true, label: t('Kullanıcılar', 'Users') },
  { id: 'workspaces', admin: false, label: t('Çalışma alanları', 'Workspaces') },
  { id: 'logs', admin: true, label: t('Kayıtlar', 'Logs') },
  { id: 'health', admin: true, label: t('Sistem sağlığı', 'System health') },
];

// ---------- giriş ----------

function renderLogin(error) {
  $app.innerHTML = `
  <div class="login"><form id="f" novalidate>
    <div class="brand"><div class="logo">W</div>Walculator Panel</div>
    <div class="field"><label for="email">${t('E-posta', 'Email')}</label>
      <input id="email" type="email" autocomplete="username" required></div>
    <div class="field"><label for="pass">${t('Şifre', 'Password')}</label>
      <input id="pass" type="password" autocomplete="current-password" required></div>
    <p class="error" role="alert" ${error ? '' : 'hidden'}>${esc(error || '')}</p>
    <button class="primary" type="submit">${t('Giriş yap', 'Sign in')}</button>
    <p class="muted" style="margin-top:14px;font-size:13px">${t(
      'Hesaplar Walculator uygulamasından oluşturulur. İlk kayıt olan kullanıcı sistem yöneticisidir.',
      'Accounts are created in the Walculator app. The first registered user is the system administrator.')}</p>
  </form></div>`;
  const f = document.getElementById('f');
  f.addEventListener('submit', async (ev) => {
    ev.preventDefault();
    const btn = f.querySelector('button');
    btn.disabled = true;
    try {
      const r = await api('POST', '/v1/auth/login', { email: f.email.value, password: f.pass.value });
      state.token = r.token;
      localStorage.setItem('walc_panel_token', r.token);
      await boot();
    } catch (e) {
      renderLogin(errText(e));
    }
  });
  document.getElementById('email').focus();
}

// ---------- kabuk ----------

function shell(page, html) {
  const pages = PAGES.filter((p) => state.me.isAdmin || !p.admin);
  $app.innerHTML = `
  <div class="shell">
    <nav class="side" aria-label="${t('Ana menü', 'Main menu')}">
      <div class="brand"><div class="logo">W</div><span>Walculator</span></div>
      ${pages.map((p) => `<a class="nav" href="#/${p.id}" ${p.id === page ? 'aria-current="page"' : ''} title="${esc(p.label)}">${ICONS[p.id]}<span>${esc(p.label)}</span></a>`).join('')}
      <div class="spacer"></div>
      <div class="who">${esc(state.me.name || '')}<br>${esc(state.me.email)}${state.me.isAdmin ? `<br><span class="badge ok">${t('Sistem yöneticisi', 'System admin')}</span>` : ''}</div>
      <a class="nav" href="#" id="logout" title="${t('Çıkış yap', 'Sign out')}">${ICONS.out}<span>${t('Çıkış yap', 'Sign out')}</span></a>
    </nav>
    <main id="main">${html}</main>
  </div>`;
  document.getElementById('logout').addEventListener('click', (e) => {
    e.preventDefault();
    logout();
  });
}

const loading = `<p class="muted">${t('Yükleniyor…', 'Loading…')}</p>`;
const head = (title, sub) => `<h1>${esc(title)}</h1><p class="sub">${esc(sub)}</p>`;
const stat = (k, v, d = '') => `<div class="card stat"><div class="k">${esc(k)}</div><div class="v">${esc(v)}</div><div class="d">${esc(d)}</div></div>`;

// ---------- sayfalar ----------

const ACTIONS = {
  'auth.register': t('Kayıt', 'Registered'), 'auth.login': t('Giriş', 'Signed in'),
  'auth.login_failed': t('Hatalı giriş', 'Failed sign-in'), 'workspace.create': t('Alan oluşturuldu', 'Workspace created'),
  'member.set': t('Yetki verildi', 'Role assigned'), 'member.remove': t('Üye çıkarıldı', 'Member removed'),
  'project.create': t('Hesap oluşturuldu', 'Calculation created'), 'project.update': t('Hesap güncellendi', 'Calculation updated'),
  'project.delete': t('Hesap silindi', 'Calculation deleted'), 'user.update': t('Kullanıcı güncellendi', 'User updated'),
};
const actionBadge = (a) =>
  `<span class="badge ${a === 'auth.login_failed' ? 'bad' : a.endsWith('delete') || a === 'member.remove' ? 'warn' : ''}">${esc(ACTIONS[a] || a)}</span>`;
const MODULES = {
  friction: t('Sürtünme kaybı', 'Friction loss'), single: t('Tek boru', 'Single pipe'), gas: t('Gaz hattı', 'Gas line'),
  network: t('Şebeke', 'Network'), pump: t('Pompa', 'Pump'), channel: t('Açık kanal', 'Open channel'), tank: t('Tank', 'Tank'),
};
const logDetail = (l) => {
  const m = l.meta || {};
  return [m.name, m.module && (MODULES[m.module] || m.module), m.email, m.role && roleLabel(m.role), m.disabled === true && t('devre dışı', 'disabled'),
    m.isAdmin === true && t('yönetici', 'admin')].filter(Boolean).join(' · ');
};
const logTable = (logs) => logs.length
  ? `<div class="table-wrap"><table><thead><tr><th>${t('Zaman', 'Time')}</th><th>${t('Kullanıcı', 'User')}</th><th>${t('İşlem', 'Action')}</th><th>${t('Ayrıntı', 'Detail')}</th><th>IP</th></tr></thead><tbody>
     ${logs.map((l) => `<tr><td class="muted" style="white-space:nowrap">${fmtDate(l.ts)}</td><td>${esc(l.user_email || '—')}</td><td>${actionBadge(l.action)}</td><td>${esc(logDetail(l))}</td><td class="mono muted">${esc(l.ip || '')}</td></tr>`).join('')}
     </tbody></table></div>`
  : `<div class="card empty">${t('Kayıt yok', 'No log entries')}</div>`;

async function pageOverview() {
  const [o, h, l] = await Promise.all([
    api('GET', '/v1/admin/overview'), api('GET', '/health'), api('GET', '/v1/admin/logs?limit=8'),
  ]);
  const c = o.counts;
  const days = [...Array(14)].map((_, i) => {
    const d = new Date(Date.now() - (13 - i) * 864e5).toISOString().slice(0, 10);
    return { d, n: o.activity.find((a) => a.day === d)?.n || 0 };
  });
  const max = Math.max(1, ...days.map((d) => d.n));
  return `${head(t('Genel bakış', 'Overview'), t('Sistemin anlık durumu', 'Current state of the system'))}
  <div class="grid">
    ${stat(t('Kullanıcı', 'Users'), c.users, `${c.active_users} ${t('son 7 günde aktif', 'active in last 7 days')}`)}
    ${stat(t('Çalışma alanı', 'Workspaces'), c.workspaces)}
    ${stat(t('Hesap', 'Calculations'), c.projects)}
    ${stat(t('Kayıt (24 sa)', 'Log entries (24h)'), c.logs_24h, `${c.failed_logins_24h} ${t('hatalı giriş', 'failed sign-ins')}`)}
    <div class="card stat"><div class="k">${t('Sistem', 'System')}</div>
      <div class="v" style="font-size:20px;padding:6px 0"><span class="dot ${h.ok ? '' : 'bad'}"></span>${h.ok ? t('Çalışıyor', 'Operational') : t('Sorun var', 'Degraded')}</div>
      <div class="d">${t('Veritabanı', 'Database')} ${h.dbLatencyMs} ms</div></div>
  </div>
  <div class="cols">
    <div class="card"><h2>${t('Hesap hareketi — son 14 gün', 'Calculation activity — last 14 days')}</h2>
      <div class="bars" role="img" aria-label="${t('Günlük hesap kaydı sayısı', 'Daily calculation saves')}">
        ${days.map((d) => `<div style="height:${(d.n / max) * 100}%" title="${d.d}: ${d.n}"></div>`).join('')}</div>
      <div class="bars-x"><span>${days[0].d.slice(5)}</span><span>${t('toplam', 'total')} ${days.reduce((a, d) => a + d.n, 0)}</span><span>${days[13].d.slice(5)}</span></div>
    </div>
    <div class="card"><h2>${t('Durum', 'Status')}</h2><dl class="kv">
      <dt>${t('Sürüm', 'Version')}</dt><dd>${esc(h.version)}${h.commit ? ` (${esc(h.commit)})` : ''}</dd>
      <dt>${t('Bölge', 'Region')}</dt><dd>${esc(h.region)}</dd>
      <dt>${t('Devre dışı kullanıcı', 'Disabled users')}</dt><dd>${c.disabled_users}</dd>
    </dl></div>
  </div>
  <h2 style="margin-top:24px">${t('Son kayıtlar', 'Recent log entries')}</h2>${logTable(l.logs)}`;
}

async function pageUsers() {
  const { users } = await api('GET', '/v1/admin/users');
  setTimeout(() => {
    document.querySelectorAll('[data-user]').forEach((b) =>
      b.addEventListener('click', async () => {
        b.disabled = true;
        try {
          await api('PATCH', `/v1/admin/users/${b.dataset.user}`, { [b.dataset.key]: b.dataset.val === 'true' });
          toast(t('Güncellendi', 'Updated'));
        } catch (e) {
          toast(errText(e));
        }
        route();
      }));
  });
  return `${head(t('Kullanıcılar', 'Users'), t('Sistem yöneticiliği ve hesap durumu', 'System administration and account status'))}
  <div class="table-wrap"><table><thead><tr><th>${t('Kullanıcı', 'User')}</th><th>${t('Durum', 'Status')}</th><th class="num">${t('Alan', 'Workspaces')}</th><th>${t('Son giriş', 'Last sign-in')}</th><th>${t('Kayıt', 'Registered')}</th><th></th></tr></thead><tbody>
  ${users.map((u) => `<tr>
    <td><strong>${esc(u.name || '—')}</strong><br><span class="muted">${esc(u.email)}</span></td>
    <td><div class="row">${u.is_admin ? `<span class="badge ok">${t('Yönetici', 'Admin')}</span>` : ''}${u.disabled ? `<span class="badge bad">${t('Devre dışı', 'Disabled')}</span>` : `<span class="badge">${t('Aktif', 'Active')}</span>`}</div></td>
    <td class="num">${u.workspaces}</td><td class="muted">${fmtDate(u.last_login_at)}</td><td class="muted">${fmtDate(u.created_at)}</td>
    <td><div class="row" style="justify-content:flex-end">
      <button class="sm" data-user="${u.id}" data-key="isAdmin" data-val="${!u.is_admin}" ${u.id === state.me.id ? 'disabled' : ''}>${u.is_admin ? t('Yöneticiliği kaldır', 'Remove admin') : t('Yönetici yap', 'Make admin')}</button>
      <button class="sm ${u.disabled ? '' : 'danger'}" data-user="${u.id}" data-key="disabled" data-val="${!u.disabled}" ${u.id === state.me.id ? 'disabled' : ''}>${u.disabled ? t('Etkinleştir', 'Enable') : t('Devre dışı bırak', 'Disable')}</button>
    </div></td></tr>`).join('')}
  </tbody></table></div>`;
}

const roleLabel = (r) => ({ owner: t('Sahip', 'Owner'), editor: t('Düzenleyici', 'Editor'), viewer: t('İzleyici', 'Viewer') })[r] || r;

async function pageWorkspaces() {
  let list;
  if (state.me.isAdmin) {
    list = (await api('GET', '/v1/admin/workspaces')).workspaces;
  } else {
    list = (await api('GET', '/v1/me')).workspaces;
  }
  setTimeout(() => document.querySelectorAll('[data-ws]').forEach((b) =>
    b.addEventListener('click', () => membersDialog(b.dataset.ws, b.dataset.name))));
  return `${head(t('Çalışma alanları', 'Workspaces'), t('Üyeler ve yetkiler: sahip yönetir, düzenleyici hesap ekler/değiştirir, izleyici yalnızca görür.', 'Members and roles: owners manage, editors add/change calculations, viewers only read.'))}
  ${list.length ? `<div class="table-wrap"><table><thead><tr><th>${t('Ad', 'Name')}</th>${state.me.isAdmin ? `<th class="num">${t('Üye', 'Members')}</th><th class="num">${t('Hesap', 'Calculations')}</th><th>${t('Oluşturma', 'Created')}</th>` : `<th>${t('Rolünüz', 'Your role')}</th>`}<th></th></tr></thead><tbody>
  ${list.map((w) => `<tr><td><strong>${esc(w.name)}</strong></td>
    ${state.me.isAdmin ? `<td class="num">${w.members}</td><td class="num">${w.projects}</td><td class="muted">${fmtDate(w.created_at)}</td>` : `<td><span class="badge">${roleLabel(w.role)}</span></td>`}
    <td style="text-align:right"><button class="sm" data-ws="${w.id}" data-name="${esc(w.name)}">${t('Üyeler ve yetkiler', 'Members & roles')}</button></td></tr>`).join('')}
  </tbody></table></div>` : `<div class="card empty">${t('Çalışma alanı yok', 'No workspaces')}</div>`}`;
}

async function membersDialog(wsId, name) {
  document.querySelector('dialog')?.remove();
  const dlg = document.createElement('dialog');
  document.body.append(dlg);
  dlg.addEventListener('close', () => { dlg.remove(); route(); });
  const draw = async (error) => {
    let members = [];
    try {
      members = (await api('GET', `/v1/workspaces/${wsId}/members`)).members;
    } catch (e) {
      error = errText(e);
    }
    const opts = (sel) => ['owner', 'editor', 'viewer'].map((r) => `<option value="${r}" ${r === sel ? 'selected' : ''}>${roleLabel(r)}</option>`).join('');
    dlg.innerHTML = `
      <h1>${esc(name)}</h1><p class="sub">${t('Üyeler ve yetkiler', 'Members & roles')}</p>
      <div class="table-wrap" style="margin-bottom:16px"><table><tbody>
      ${members.map((m) => `<tr><td><strong>${esc(m.name || '—')}</strong><br><span class="muted">${esc(m.email)}</span></td>
        <td style="width:150px"><select aria-label="${t('Rol', 'Role')}" data-email="${esc(m.email)}">${opts(m.role)}</select></td>
        <td style="width:1%"><button class="sm danger" data-remove="${m.id}">${t('Çıkar', 'Remove')}</button></td></tr>`).join('')}
      </tbody></table></div>
      <form id="add"><h2>${t('Üye ekle', 'Add member')}</h2>
        <div class="toolbar"><div style="flex:1 1 220px"><label for="m-email">${t('E-posta', 'Email')}</label><input id="m-email" type="email" required></div>
        <div style="flex:0 1 150px"><label for="m-role">${t('Rol', 'Role')}</label><select id="m-role">${opts('editor')}</select></div>
        <button class="primary" type="submit">${t('Ekle', 'Add')}</button></div>
      </form>
      <p class="error" role="alert" ${error ? '' : 'hidden'}>${esc(error || '')}</p>
      <div class="row" style="justify-content:flex-end;margin-top:8px"><button id="close">${t('Kapat', 'Close')}</button></div>`;
    const act = (fn) => async (ev) => {
      ev.preventDefault?.();
      try { await fn(ev); await draw(); } catch (e) { await draw(errText(e)); }
    };
    dlg.querySelector('#close').addEventListener('click', () => dlg.close());
    dlg.querySelector('#add').addEventListener('submit', act(() =>
      api('POST', `/v1/workspaces/${wsId}/members`, { email: dlg.querySelector('#m-email').value, role: dlg.querySelector('#m-role').value })));
    dlg.querySelectorAll('select[data-email]').forEach((s) => s.addEventListener('change', act(() =>
      api('POST', `/v1/workspaces/${wsId}/members`, { email: s.dataset.email, role: s.value }))));
    dlg.querySelectorAll('[data-remove]').forEach((b) => b.addEventListener('click', act(() =>
      api('DELETE', `/v1/workspaces/${wsId}/members/${b.dataset.remove}`))));
  };
  await draw();
  dlg.showModal();
}

async function pageLogs() {
  const sp = new URLSearchParams(location.hash.split('?')[1] || '');
  const action = sp.get('action') || '';
  const before = sp.get('before') || '';
  const { logs } = await api('GET', `/v1/admin/logs?limit=100${action ? `&action=${encodeURIComponent(action)}` : ''}${before ? `&before=${before}` : ''}`);
  setTimeout(() => {
    document.getElementById('flt')?.addEventListener('change', (e) => { location.hash = `#/logs${e.target.value ? `?action=${e.target.value}` : ''}`; });
  });
  const filters = [['', t('Tüm işlemler', 'All actions')], ['auth.', t('Giriş / kayıt', 'Sign-in / registration')], ['project.', t('Hesaplar', 'Calculations')], ['member.', t('Yetkilendirme', 'Permissions')], ['workspace.', t('Çalışma alanları', 'Workspaces')], ['user.', t('Kullanıcı yönetimi', 'User management')]];
  const last = logs[logs.length - 1];
  return `${head(t('Kayıtlar', 'Logs'), t('Kim, ne zaman, ne yaptı', 'Who did what, and when'))}
  <div class="toolbar"><div><label for="flt">${t('Filtre', 'Filter')}</label><select id="flt">${filters.map(([v, l]) => `<option value="${v}" ${v === action ? 'selected' : ''}>${esc(l)}</option>`).join('')}</select></div></div>
  ${logTable(logs)}
  <div class="row" style="margin-top:12px">
    ${before ? `<a class="btn" href="#/logs${action ? `?action=${action}` : ''}">${t('En yeniler', 'Newest')}</a>` : ''}
    ${logs.length === 100 ? `<a class="btn" href="#/logs?${action ? `action=${action}&` : ''}before=${last.id}">${t('Daha eski', 'Older')}</a>` : ''}
  </div>`;
}

async function pageHealth() {
  const samples = [];
  for (let i = 0; i < 3; i++) {
    const t0 = performance.now();
    const h = await api('GET', '/health').catch(() => ({ ok: false }));
    samples.push({ ...h, rt: Math.round(performance.now() - t0) });
  }
  const h = samples[samples.length - 1];
  const avg = (k) => Math.round(samples.reduce((a, s) => a + (s[k] || 0), 0) / samples.length);
  setTimeout(() => document.getElementById('again')?.addEventListener('click', route));
  return `${head(t('Sistem sağlığı', 'System health'), t('API ve veritabanı denetimi (3 ölçüm ortalaması)', 'API and database check (average of 3 samples)'))}
  <div class="grid">
    <div class="card stat"><div class="k">API</div><div class="v" style="font-size:20px;padding:6px 0"><span class="dot ${h.ok === undefined ? 'bad' : ''}"></span>${h.version ? t('Çalışıyor', 'Up') : t('Yanıt yok', 'No response')}</div><div class="d">${t('Yanıt süresi', 'Response time')} ${avg('rt')} ms</div></div>
    <div class="card stat"><div class="k">${t('Veritabanı', 'Database')}</div><div class="v" style="font-size:20px;padding:6px 0"><span class="dot ${h.db === 'up' ? '' : 'bad'}"></span>${h.db === 'up' ? t('Çalışıyor', 'Up') : t('Erişilemiyor', 'Down')}</div><div class="d">${t('Sorgu süresi', 'Query time')} ${avg('dbLatencyMs')} ms</div></div>
  </div>
  <div class="card" style="max-width:520px"><h2>${t('Ayrıntılar', 'Details')}</h2><dl class="kv">
    <dt>${t('Sürüm', 'Version')}</dt><dd>${esc(h.version || '—')}${h.commit ? ` (${esc(h.commit)})` : ''}</dd>
    <dt>${t('Bölge', 'Region')}</dt><dd>${esc(h.region || '—')}</dd>
    <dt>Node.js</dt><dd>${esc(h.node || '—')}</dd>
    <dt>${t('İşlev çalışma süresi', 'Function uptime')}</dt><dd>${h.uptimeSec ?? '—'} s</dd>
    <dt>${t('Sunucu saati', 'Server time')}</dt><dd>${fmtDate(h.time)}</dd>
  </dl></div>
  <div class="row" style="margin-top:14px"><button id="again">${t('Yeniden denetle', 'Check again')}</button></div>`;
}

const RENDER = { overview: pageOverview, users: pageUsers, workspaces: pageWorkspaces, logs: pageLogs, health: pageHealth };

async function route() {
  if (!state.me) return;
  let page = (location.hash.replace(/^#\//, '').split('?')[0]) || '';
  const allowed = PAGES.filter((p) => state.me.isAdmin || !p.admin).map((p) => p.id);
  if (!allowed.includes(page)) page = allowed[0];
  shell(page, loading);
  try {
    const html = await RENDER[page]();
    if (state.me) document.getElementById('main').innerHTML = html;
  } catch (e) {
    if (state.me) document.getElementById('main').innerHTML = `<p class="error" role="alert">${esc(errText(e))}</p>`;
  }
}

function render() {
  if (!state.token) return renderLogin();
  route();
}

async function boot() {
  if (!state.token) return renderLogin();
  try {
    const me = await api('GET', '/v1/me');
    state.me = me.user;
    route();
  } catch (e) {
    if (state.token) renderLogin(errText(e));
  }
}

window.addEventListener('hashchange', route);
boot();
