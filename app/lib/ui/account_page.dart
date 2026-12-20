import 'package:material_ui/material_ui.dart';

import '../data/store.dart';
import 'common.dart';
import 'sheets.dart';

String apiErrorText(T t, Object e) {
  if (e is ApiException) {
    return switch (e.code) {
      'invalid_credentials' => t('E-posta veya şifre hatalı', 'Wrong email or password'),
      'email_taken' => t('Bu e-posta zaten kayıtlı', 'This email is already registered'),
      'weak_password' => t('Şifre en az 8 karakter olmalı', 'Password must be at least 8 characters'),
      'invalid_email' => t('Geçerli bir e-posta girin', 'Enter a valid email'),
      'disabled' => t('Hesap devre dışı bırakılmış', 'Account is disabled'),
      'wrong_password' => t('Şifre hatalı', 'Wrong password'),
      'last_owner' => t('Başka üyeleri olan bir çalışma alanının tek sahibisiniz. Önce panelden başka bir sahip atayın.',
          'You are the only owner of a workspace with other members. Assign another owner in the panel first.'),
      'last_admin' => t('Tek sistem yöneticisisiniz. Önce panelden başka bir yönetici atayın.',
          'You are the only system administrator. Assign another one in the panel first.'),
      'forbidden' => t('Bu işlem için yetkiniz yok', 'You are not allowed to do this'),
      _ => '${t('Sunucu hatası', 'Server error')} (${e.code})',
    };
  }
  return t('Sunucuya ulaşılamadı. İnternet bağlantısını kontrol edin.',
      'Cannot reach the server. Check your internet connection.');
}

class AccountPage extends StatefulWidget {
  const AccountPage({super.key});
  @override
  State<AccountPage> createState() => _AccountPageState();
}

class _AccountPageState extends State<AccountPage> {
  final _form = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _pass = TextEditingController();
  final _name = TextEditingController();
  bool _register = false;
  bool _busy = false;
  bool _show = false;
  String? _error;

  @override
  void dispose() {
    _email.dispose();
    _pass.dispose();
    _name.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_form.currentState!.validate()) return;
    final t = T.of(context);
    final store = StoreScope.read(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await store.auth(_email.text.trim(), _pass.text,
          name: _register ? _name.text.trim() : null);
      _pass.clear();
    } catch (e) {
      if (mounted) setState(() => _error = apiErrorText(t, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final store = StoreScope.of(context);
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(title: Text(t('Hesap', 'Account'))),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            child: ListView(
              padding: const EdgeInsets.all(20),
              children: store.loggedIn ? _account(t, store, cs) : _login(t, cs),
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _login(T t, ColorScheme cs) => [
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
              color: cs.surfaceContainer, borderRadius: BorderRadius.circular(12)),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Icon(Icons.offline_bolt_outlined, color: cs.tertiary),
            const SizedBox(width: 10),
            Expanded(
                child: Text(
                    t('Giriş yapmadan da tüm hesapları bu cihazda yapabilirsiniz. Giriş; ekiple paylaşım ve cihazlar arası senkron içindir.',
                        'You can do every calculation on this device without signing in. Signing in is for team sharing and sync across devices.'),
                    style: const TextStyle(height: 1.4))),
          ]),
        ),
        const SizedBox(height: 20),
        Form(
          key: _form,
          child: AutofillGroup(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (_register) ...[
                TextFormField(
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  autofillHints: const [AutofillHints.name],
                  decoration: InputDecoration(labelText: t('Ad soyad', 'Full name')),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? t('Adınızı girin', 'Enter your name')
                      : null,
                ),
                const SizedBox(height: 12),
              ],
              TextFormField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                autofillHints: const [AutofillHints.email],
                decoration: InputDecoration(labelText: t('E-posta', 'Email')),
                validator: (v) => RegExp(r'^\S+@\S+\.\S+$').hasMatch((v ?? '').trim())
                    ? null
                    : t('Geçerli bir e-posta girin', 'Enter a valid email'),
              ),
              const SizedBox(height: 12),
              TextFormField(
                controller: _pass,
                obscureText: !_show,
                autofillHints: [
                  _register ? AutofillHints.newPassword : AutofillHints.password
                ],
                onFieldSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  labelText: t('Şifre', 'Password'),
                  helperText: _register ? t('En az 8 karakter', 'At least 8 characters') : null,
                  suffixIcon: IconButton(
                      tooltip: _show ? t('Şifreyi gizle', 'Hide password') : t('Şifreyi göster', 'Show password'),
                      onPressed: () => setState(() => _show = !_show),
                      icon: Icon(_show ? Icons.visibility_off : Icons.visibility)),
                ),
                validator: (v) => (v ?? '').length < (_register ? 8 : 1)
                    ? (_register
                        ? t('Şifre en az 8 karakter olmalı', 'Password must be at least 8 characters')
                        : t('Şifrenizi girin', 'Enter your password'))
                    : null,
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: Text(_error!,
                      style: TextStyle(color: cs.error, fontWeight: FontWeight.w600)),
                ),
              const SizedBox(height: 20),
              FilledButton(
                onPressed: _busy ? null : _submit,
                child: _busy
                    ? const SizedBox(
                        width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5))
                    : Text(_register ? t('Hesap oluştur', 'Create account') : t('Giriş yap', 'Sign in')),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _busy
                    ? null
                    : () => setState(() {
                          _register = !_register;
                          _error = null;
                        }),
                child: Text(_register
                    ? t('Hesabım var, giriş yap', 'I have an account, sign in')
                    : t('Hesabım yok, kayıt ol', 'No account yet, register')),
              ),
            ]),
          ),
        ),
      ];

  List<Widget> _account(T t, Store store, ColorScheme cs) => [
        Card(
          child: ListTile(
            leading: CircleAvatar(
                backgroundColor: cs.primary,
                foregroundColor: cs.onPrimary,
                child: Text((store.userName.isEmpty ? store.userEmail : store.userName)
                    .substring(0, 1)
                    .toUpperCase())),
            title: Text(store.userName.isEmpty ? store.userEmail : store.userName,
                style: const TextStyle(fontWeight: FontWeight.w700)),
            subtitle: Text(store.userEmail),
          ),
        ),
        SectionTitle(t('Senkronizasyon', 'Sync')),
        Card(
          child: ListTile(
            leading: Icon(switch (store.syncState) {
              SyncState.syncing => Icons.sync,
              SyncState.offline => Icons.cloud_off_outlined,
              SyncState.error => Icons.sync_problem,
              SyncState.idle => Icons.cloud_done_outlined,
            }),
            title: Text(switch (store.syncState) {
              SyncState.syncing => t('Senkronize ediliyor…', 'Syncing…'),
              SyncState.offline => t('Çevrimdışı', 'Offline'),
              SyncState.error => t('Senkron hatası', 'Sync error'),
              SyncState.idle => store.dirtyCount > 0
                  ? t('${store.dirtyCount} değişiklik bekliyor', '${store.dirtyCount} changes pending')
                  : t('Güncel', 'Up to date'),
            }),
            subtitle: Text(t('Değişiklikler cihazda saklanır, bağlantı olduğunda gönderilir.',
                'Changes are stored on device and sent when a connection is available.')),
            trailing: IconButton(
                tooltip: t('Şimdi senkronize et', 'Sync now'),
                onPressed: store.sync,
                icon: const Icon(Icons.refresh)),
          ),
        ),
        SectionTitle(t('Çalışma alanları', 'Workspaces')),
        Card(
          child: Column(children: [
            for (final w in store.workspaces) ...[
              ListTile(
                leading: const Icon(Icons.groups_outlined),
                title: Text(w.name, style: const TextStyle(fontWeight: FontWeight.w600)),
                subtitle: Text(switch (w.role) {
                  'owner' => t('Sahip', 'Owner'),
                  'editor' => t('Düzenleyebilir', 'Can edit'),
                  _ => t('Yalnızca görüntüler', 'View only'),
                }),
                trailing: w.id == store.currentWs
                    ? Icon(Icons.check_circle, color: cs.tertiary)
                    : null,
                onTap: () => store.setWorkspace(w.id),
              ),
              const Divider(),
            ],
            ListTile(
              leading: const Icon(Icons.add),
              title: Text(t('Yeni çalışma alanı', 'New workspace')),
              onTap: () async {
                final messenger = ScaffoldMessenger.of(context);
                final name = await promptText(context,
                    title: t('Yeni çalışma alanı', 'New workspace'),
                    label: t('Ad', 'Name'));
                if (name == null || name.isEmpty) return;
                try {
                  final w = await store.createWorkspace(name);
                  store.setWorkspace(w.id);
                } catch (e) {
                  messenger.showSnackBar(SnackBar(content: Text(apiErrorText(t, e))));
                }
              },
            ),
          ]),
        ),
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
              t('Üye ekleme ve yetkilendirme yönetim panelinden yapılır: $apiBase/panel/',
                  'Members and permissions are managed in the admin panel: $apiBase/panel/'),
              style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
        ),
        const SizedBox(height: 24),
        OutlinedButton.icon(
          onPressed: () async {
            final pending = store.dirtyCount;
            if (pending > 0) {
              final ok = await showDialog<bool>(
                context: context,
                builder: (ctx) => AlertDialog(
                  title: Text(t('Çıkış yapılsın mı?', 'Sign out?')),
                  content: Text(t(
                      '$pending değişiklik henüz gönderilmedi. Bunlar cihazda kalır ve tekrar giriş yapınca gönderilir.',
                      '$pending changes are not uploaded yet. They stay on this device and are sent when you sign in again.')),
                  actions: [
                    TextButton(
                        onPressed: () => Navigator.pop(ctx, false),
                        child: Text(t('Vazgeç', 'Cancel'))),
                    FilledButton(
                        onPressed: () => Navigator.pop(ctx, true),
                        child: Text(t('Çıkış yap', 'Sign out'))),
                  ],
                ),
              );
              if (ok != true) return;
            }
            await store.logout();
          },
          icon: const Icon(Icons.logout),
          label: Text(t('Çıkış yap', 'Sign out')),
        ),
        const SizedBox(height: 8),
        TextButton.icon(
          style: TextButton.styleFrom(foregroundColor: cs.error),
          onPressed: () => showDialog<void>(
              context: context, builder: (_) => DeleteAccountDialog(onDelete: store.deleteAccount)),
          icon: const Icon(Icons.delete_outline),
          label: Text(t('Hesabı sil', 'Delete account')),
        ),
      ];
}

/// Hesabı kalıcı silmeden önce şifreyi yeniden ister.
class DeleteAccountDialog extends StatefulWidget {
  final Future<void> Function(String password) onDelete;
  const DeleteAccountDialog({super.key, required this.onDelete});
  @override
  State<DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends State<DeleteAccountDialog> {
  final _pass = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _pass.dispose();
    super.dispose();
  }

  Future<void> _delete() async {
    final t = T.of(context);
    final nav = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.onDelete(_pass.text);
      nav.pop();
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = apiErrorText(t, e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = T.of(context);
    final cs = Theme.of(context).colorScheme;
    return AlertDialog(
      scrollable: true,
      title: Text(t('Hesap kalıcı olarak silinsin mi?', 'Delete the account permanently?')),
      content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(t(
            'Hesabınız ve yalnız size ait çalışma alanlarındaki projeler sunucudan silinir. Bu işlem geri alınamaz. "Bu cihaz" alanındaki projelere dokunulmaz.',
            'Your account and the projects in workspaces that only you use are deleted from the server. This cannot be undone. Projects under "This device" are not touched.')),
        const SizedBox(height: 16),
        TextField(
          controller: _pass,
          obscureText: true,
          enabled: !_busy,
          autofillHints: const [AutofillHints.password],
          onChanged: (_) => setState(() {}),
          decoration: InputDecoration(labelText: t('Şifre', 'Password'), errorText: _error, errorMaxLines: 4),
        ),
      ]),
      actions: [
        TextButton(onPressed: _busy ? null : () => Navigator.pop(context), child: Text(t('Vazgeç', 'Cancel'))),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
          onPressed: _busy || _pass.text.isEmpty ? null : _delete,
          child: Text(t('Hesabı sil', 'Delete account')),
        ),
      ],
    );
  }
}
