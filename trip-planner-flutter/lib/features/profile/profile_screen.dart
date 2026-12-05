import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/api/api_exception.dart';
import '../../core/auth/auth_controller.dart';
import '../../core/config/app_config.dart';
import '../../core/data/data_providers.dart';
import '../../core/models/user.dart';
import '../../core/sync/sync_engine.dart';
import '../../core/ui/responsive.dart';
import '../../core/ui/theme.dart';
import '../../core/ui/toast.dart';
import '../../core/ui/widgets.dart';
import '../../core/util/constants.dart';
import '../../core/util/format.dart';
import '../../core/util/json.dart';
import 'avatar_editor.dart';
import 'profile_logic.dart';

/// Profile & settings tab. Port of `trip-planner-web/src/app/profile/page.tsx`.
class ProfileScreen extends ConsumerWidget {
  const ProfileScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final user = ref.watch(authProvider).user;
    final online = ref.watch(onlineProvider);
    if (isWebLayout(context)) return _webLayout(context, user, online);
    return Scaffold(
      appBar: AppBar(title: const Text('Profile')),
      body: user == null
          ? const LoadingBlock()
          : Align(
              alignment: Alignment.topCenter,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 720),
                child: ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    if (!online) ...[const _OfflineBanner(), const SizedBox(height: 12)],
                    SectionCard(child: AvatarEditor(user: user)),
                    const SizedBox(height: 12),
                    _ProfileForm(key: ValueKey('form-${user.id}'), user: user),
                    const SizedBox(height: 12),
                    _NotificationsCard(user: user),
                    const SizedBox(height: 12),
                    _ConnectionsCard(user: user),
                    const SizedBox(height: 12),
                    const _PasswordCard(),
                    const SizedBox(height: 12),
                    const _ConnectionCard(),
                    const SizedBox(height: 12),
                    if (user.isAdmin) ...[
                      const _AdminLinkCard(),
                      const SizedBox(height: 12),
                    ],
                    OutlinedButton.icon(
                      onPressed: () => _logout(context, ref),
                      icon: const Icon(Icons.logout),
                      label: const Text('Log out'),
                    ),
                    const SizedBox(height: 12),
                    const _DeleteAccountCard(),
                    const SizedBox(height: 24),
                  ],
                ),
              ),
            ),
    );
  }

  /// Browser layout (PWA `profile/page.tsx`): a centered max-w-3xl stack of cards under the page title.
  /// No "Connection" card (server address) and no "Log out" row: the top bar avatar menu logs out.
  Widget _webLayout(BuildContext context, AppUser? user, bool online) {
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: user == null
          ? const LoadingBlock()
          : SingleChildScrollView(
              child: PageContainer(
                maxWidth: 768,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  const WebPageHeader(title: 'Profile & settings'),
                  if (!online) ...[const _OfflineBanner(), const SizedBox(height: 24)],
                  _ProfileForm(key: ValueKey('form-${user.id}'), user: user, top: AvatarEditor(user: user, web: true)),
                  const SizedBox(height: 24),
                  _NotificationsCard(user: user),
                  const SizedBox(height: 24),
                  _ConnectionsCard(user: user),
                  const SizedBox(height: 24),
                  const _PasswordCard(),
                  const SizedBox(height: 24),
                  if (user.isAdmin) ...[const _AdminLinkCard(), const SizedBox(height: 24)],
                  const _DeleteAccountCard(),
                ]),
              ),
            ),
    );
  }

  Future<void> _logout(BuildContext context, WidgetRef ref) async {
    final pending = ref.read(pendingCountProvider(null)).value ?? ref.read(syncProvider).pending;
    final ok = await confirmDialog(
      context,
      title: 'Log out?',
      message: logoutMessage(pending),
      confirmLabel: 'Log out',
      destructive: pending > 0,
    );
    if (!ok) return;
    await ref.read(authProvider.notifier).logout();
  }
}

/// Link to the administration area (administrators only).
class _AdminLinkCard extends StatelessWidget {
  const _AdminLinkCard();

  @override
  Widget build(BuildContext context) => Card(
        child: ListTile(
          leading: const Icon(Icons.admin_panel_settings_outlined, color: brand),
          title: const Text('Administration', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const Text('Statistics, moderation and accounts'),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => context.push('/admin'),
        ),
      );
}

class _OfflineBanner extends StatelessWidget {
  const _OfflineBanner();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(color: warning.withValues(alpha: 0.1), borderRadius: BorderRadius.circular(10), border: Border.all(color: warning.withValues(alpha: 0.4))),
        child: const Row(children: [
          Icon(Icons.cloud_off, color: warning, size: 20),
          SizedBox(width: 10),
          Expanded(child: Text('Offline - profile changes need a connection.', style: TextStyle(color: warning))),
        ]),
      );
}

// ---------------------------------------------------------------------------- profile form
class _ProfileForm extends ConsumerStatefulWidget {
  const _ProfileForm({super.key, required this.user, this.top});

  final AppUser user;

  /// Shown above the fields inside the card (the avatar row on the web).
  final Widget? top;

  @override
  ConsumerState<_ProfileForm> createState() => _ProfileFormState();
}

class _ProfileFormState extends ConsumerState<_ProfileForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _name = TextEditingController(text: widget.user.name);
  late String _currency = widget.user.baseCurrency;
  String? _country;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    final code = widget.user.homeCountry;
    _country = countries.any((c) => c.$1 == code) ? code : null;
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() => _saving = true);
    try {
      final data = await ref.read(apiClientProvider).patch('/users/me', body: profilePatch(name: _name.text, baseCurrency: _currency, homeCountry: _country));
      await ref.read(authProvider.notifier).setUser(asMap(data));
      toast('Profile saved');
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final currencyList = currencies.contains(_currency) ? currencies : [_currency, ...currencies];
    final web = isWebLayout(context);
    final currencyField = FieldBox(
      label: 'Base currency',
      child: DropdownButtonFormField<String>(
        initialValue: _currency,
        isExpanded: true,
        items: [for (final c in currencyList) DropdownMenuItem(value: c, child: Text(c))],
        onChanged: (v) => setState(() => _currency = v ?? _currency),
      ),
    );
    final countryField = FieldBox(
      label: 'Home country',
      hint: 'Drives the "abroad" checklist items',
      child: DropdownButtonFormField<String?>(
        initialValue: _country,
        isExpanded: true,
        items: [
          const DropdownMenuItem<String?>(value: null, child: Text('Not set')),
          for (final c in countries) DropdownMenuItem<String?>(value: c.$1, child: Text(c.$2)),
        ],
        onChanged: (v) => setState(() => _country = v),
      ),
    );
    return SectionCard(
      title: 'Profile',
      padding: EdgeInsets.all(web ? 24 : 16),
      child: Form(
        key: _formKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (widget.top != null) ...[widget.top!, const SizedBox(height: 24)],
          FieldBox(
            label: 'Name',
            child: TextFormField(controller: _name, textCapitalization: TextCapitalization.words, validator: (v) => validateProfileName(v ?? '')),
          ),
          const SizedBox(height: 14),
          FieldBox(
            label: 'Email',
            hint: 'The email cannot be changed',
            child: TextFormField(initialValue: widget.user.email, enabled: false),
          ),
          const SizedBox(height: 14),
          if (web)
            // PWA: home country and base currency side by side
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: countryField),
              const SizedBox(width: 16),
              Expanded(child: currencyField),
            ])
          else ...[
            currencyField,
            const SizedBox(height: 14),
            countryField,
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: (_saving || !online) ? null : _save,
              child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Save profile'),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------- notifications
class _NotificationsCard extends ConsumerStatefulWidget {
  const _NotificationsCard({required this.user});

  final AppUser user;

  @override
  ConsumerState<_NotificationsCard> createState() => _NotificationsCardState();
}

class _NotificationsCardState extends ConsumerState<_NotificationsCard> {
  bool _busy = false;

  Future<void> _toggle(bool value) async {
    setState(() => _busy = true);
    try {
      final data = await ref.read(apiClientProvider).patch('/users/me/notifications', body: {'forumReplies': value});
      await ref.read(authProvider.notifier).setUser(asMap(data));
    } catch (e) {
      toast(errorMessage(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    return SectionCard(
      title: 'Notifications',
      padding: EdgeInsets.all(isWebLayout(context) ? 24 : 16),
      subtitle: 'Get notified when someone replies to a forum thread you follow.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: const Text('Forum replies'),
          value: widget.user.forumReplyNotifications,
          onChanged: (_busy || !online) ? null : _toggle,
        ),
        const Divider(),
        const SizedBox(height: 8),
        const Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Icon(Icons.info_outline, size: 16, color: muted),
          SizedBox(width: 8),
          Expanded(
            child: Text(
              'Push notifications on phones need Firebase configuration and are not enabled in this build.',
              style: TextStyle(color: muted, fontSize: 12.5),
            ),
          ),
        ]),
      ]),
    );
  }
}

// ---------------------------------------------------------------------------- recent connections
/// Last logins of the account (IP address, device, date) recorded by the API.
/// Port of `RecentConnections` in `trip-planner-web/src/app/profile/page.tsx`.
class _ConnectionsCard extends ConsumerStatefulWidget {
  const _ConnectionsCard({required this.user});

  final AppUser user;

  @override
  ConsumerState<_ConnectionsCard> createState() => _ConnectionsCardState();
}

class _ConnectionsCardState extends ConsumerState<_ConnectionsCard> {
  @override
  void initState() {
    super.initState();
    // refresh from the API so the list includes connections made on other devices (offline: keep the cached copy)
    Future.microtask(() async {
      if (!ref.read(onlineProvider)) return;
      try {
        await ref.read(authProvider.notifier).refreshProfile();
      } catch (_) {
        // the cached list stays on screen
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final history = widget.user.loginHistory;
    final web = isWebLayout(context);
    return SectionCard(
      title: 'Recent connections',
      padding: EdgeInsets.all(web ? 24 : 16),
      subtitle: 'IP address and device of your last ${history.isEmpty ? 10 : history.length} logins. If you do not recognise one, change your password.',
      child: history.isEmpty
          ? const Text('No connection recorded yet - it appears after your next login.', style: TextStyle(color: muted, fontSize: 13.5))
          : (web ? _ConnectionsTable(history: history) : _ConnectionsList(history: history)),
    );
  }
}

/// Browser layout: Date / IP address / Device / Type table.
class _ConnectionsTable extends StatelessWidget {
  const _ConnectionsTable({required this.history});

  final List<LoginEvent> history;

  static const _head = TextStyle(color: muted, fontSize: 12, fontWeight: FontWeight.w600, letterSpacing: 0.4);

  @override
  Widget build(BuildContext context) {
    Widget row(Widget date, Widget ip, Widget device, Widget type) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
            Expanded(flex: 5, child: date),
            Expanded(flex: 3, child: ip),
            Expanded(flex: 4, child: device),
            SizedBox(width: 70, child: type),
          ]),
        );
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      row(const Text('DATE', style: _head), const Text('IP ADDRESS', style: _head), const Text('DEVICE', style: _head), const Text('TYPE', style: _head)),
      for (var i = 0; i < history.length; i++) ...[
        const Divider(height: 1),
        row(
          Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text(connectionDateLabel(history[i].at), style: const TextStyle(fontSize: 14)),
            if (i == 0) const TagBadge('Latest'),
          ]),
          Text(history[i].ip, style: const TextStyle(fontFamily: 'monospace', fontSize: 12.5), overflow: TextOverflow.ellipsis),
          Row(children: [
            const Icon(Icons.devices_outlined, size: 16, color: muted),
            const SizedBox(width: 6),
            Expanded(child: Text(connectionDeviceLabel(history[i]), style: const TextStyle(fontSize: 14), overflow: TextOverflow.ellipsis)),
          ]),
          Text(connectionTypeLabel(history[i]), style: const TextStyle(fontSize: 14)),
        ),
      ],
    ]);
  }
}

/// Mobile layout: one tile per connection (device + date, then IP and type).
class _ConnectionsList extends StatelessWidget {
  const _ConnectionsList({required this.history});

  final List<LoginEvent> history;

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var i = 0; i < history.length; i++) ...[
          if (i > 0) const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 2), child: Icon(Icons.devices_outlined, size: 20, color: muted)),
              const SizedBox(width: 12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Text(connectionDeviceLabel(history[i]), style: const TextStyle(fontWeight: FontWeight.w600)),
                    if (i == 0) const TagBadge('Latest'),
                  ]),
                  const SizedBox(height: 2),
                  Text(connectionDateLabel(history[i].at), style: const TextStyle(color: muted, fontSize: 12.5)),
                  Text('${history[i].ip} - ${connectionTypeLabel(history[i])}', style: const TextStyle(color: muted, fontSize: 12.5)),
                ]),
              ),
            ]),
          ),
        ],
      ]);
}

// ---------------------------------------------------------------------------- password
class _PasswordCard extends ConsumerStatefulWidget {
  const _PasswordCard();

  @override
  ConsumerState<_PasswordCard> createState() => _PasswordCardState();
}

class _PasswordCardState extends ConsumerState<_PasswordCard> {
  final _formKey = GlobalKey<FormState>();
  final _current = TextEditingController();
  final _next = TextEditingController();
  final _confirm = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _current.dispose();
    _next.dispose();
    _confirm.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).patch('/users/me/password', body: {'currentPassword': _current.text, 'newPassword': _next.text});
      _current.clear();
      _next.clear();
      _confirm.clear();
      _formKey.currentState?.reset();
      toast('Password changed');
    } catch (e) {
      final message = e is ApiException ? (e.fieldError('currentPassword') ?? e.message) : errorMessage(e);
      if (mounted) setState(() => _error = message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(onlineProvider);
    final web = isWebLayout(context);
    final currentField = FieldBox(
      label: 'Current password',
      child: TextFormField(controller: _current, obscureText: true, autofillHints: const [AutofillHints.password], validator: (v) => validateCurrentPassword(v ?? '')),
    );
    final newField = FieldBox(
      label: 'New password',
      hint: 'At least $minPasswordLength characters',
      child: TextFormField(
        controller: _next,
        obscureText: true,
        autofillHints: const [AutofillHints.newPassword],
        validator: (v) => validateNewPassword(v ?? '', currentPassword: _current.text),
      ),
    );
    final confirmField = FieldBox(
      label: 'Confirm new password',
      child: TextFormField(controller: _confirm, obscureText: true, validator: (v) => validatePasswordConfirmation(v ?? '', _next.text)),
    );
    return SectionCard(
      title: 'Password',
      padding: EdgeInsets.all(web ? 24 : 16),
      child: Form(
        key: _formKey,
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: danger)),
            const SizedBox(height: 10),
          ],
          if (web) ...[
            // PWA: current and new password side by side (the confirmation goes below)
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: currentField),
              const SizedBox(width: 16),
              Expanded(child: newField),
            ]),
            const SizedBox(height: 14),
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: confirmField),
              const SizedBox(width: 16),
              const Expanded(child: SizedBox.shrink()),
            ]),
          ] else ...[
            currentField,
            const SizedBox(height: 14),
            newField,
            const SizedBox(height: 14),
            confirmField,
          ],
          const SizedBox(height: 16),
          Align(
            alignment: Alignment.centerRight,
            child: FilledButton(
              onPressed: (_saving || !online) ? null : _save,
              child: _saving ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Change password'),
            ),
          ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------------------- connection / sync
class _ConnectionCard extends ConsumerStatefulWidget {
  const _ConnectionCard();

  @override
  ConsumerState<_ConnectionCard> createState() => _ConnectionCardState();
}

class _ConnectionCardState extends ConsumerState<_ConnectionCard> {
  Future<void> _edit() async {
    final url = await showDialog<String>(context: context, builder: (_) => _ServerDialog(initial: AppConfig.baseUrl));
    if (url == null) return;
    await AppConfig.setBaseUrl(url);
    if (!mounted) return;
    setState(() {});
    toast('Server address saved');
  }

  Future<void> _reset() async {
    await AppConfig.resetBaseUrl();
    if (!mounted) return;
    setState(() {});
    toast('Server address reset');
  }

  Future<void> _syncNow() async {
    try {
      await ref.read(syncProvider.notifier).flushOutbox();
      final status = ref.read(syncProvider);
      if (status.pending == 0) {
        toast('Everything is synced');
      } else if (status.lastError != null) {
        toast(status.lastError!, error: true);
      }
    } catch (e) {
      toast(errorMessage(e), error: true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final sync = ref.watch(syncProvider);
    final pending = ref.watch(pendingCountProvider(null)).value ?? sync.pending;
    return SectionCard(
      title: 'Connection',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Text('Server', style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        const SizedBox(height: 4),
        SelectableText(AppConfig.baseUrl, style: const TextStyle(color: muted)),
        const SizedBox(height: 8),
        Wrap(spacing: 8, children: [
          OutlinedButton.icon(onPressed: _edit, icon: const Icon(Icons.edit_outlined, size: 18), label: const Text('Change')),
          TextButton(onPressed: _reset, child: const Text('Reset')),
        ]),
        const Divider(height: 28),
        Row(children: [
          Icon(sync.online ? Icons.cloud_done_outlined : Icons.cloud_off, size: 20, color: sync.online ? brand : warning),
          const SizedBox(width: 8),
          Text(sync.online ? 'Online' : 'Offline', style: const TextStyle(fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 6),
        Text(pendingLabel(pending), style: TextStyle(color: pending > 0 ? warning : muted)),
        Text(sync.lastSyncedAt == null ? 'Last sync: not yet in this session' : 'Last sync: ${relativeTime(sync.lastSyncedAt!)}', style: const TextStyle(color: muted)),
        if (sync.lastError != null) Padding(padding: const EdgeInsets.only(top: 4), child: Text(sync.lastError!, style: const TextStyle(color: danger, fontSize: 12.5))),
        const SizedBox(height: 10),
        FilledButton.icon(
          onPressed: (sync.syncing || !sync.online) ? null : _syncNow,
          icon: sync.syncing ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Icon(Icons.sync, size: 18),
          label: Text(sync.syncing ? 'Syncing...' : 'Sync now'),
        ),
      ]),
    );
  }
}

class _ServerDialog extends StatefulWidget {
  const _ServerDialog({required this.initial});

  final String initial;

  @override
  State<_ServerDialog> createState() => _ServerDialogState();
}

class _ServerDialogState extends State<_ServerDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _controller = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Server address'),
        content: Form(
          key: _formKey,
          child: TextFormField(
            controller: _controller,
            keyboardType: TextInputType.url,
            autofocus: true,
            decoration: const InputDecoration(hintText: 'http://192.168.1.20:4000'),
            validator: (v) => validateServerUrl(v ?? ''),
            onFieldSubmitted: (_) => _submit(),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Cancel')),
          FilledButton(onPressed: _submit, child: const Text('Save')),
        ],
      );

  void _submit() {
    if (_formKey.currentState?.validate() ?? false) Navigator.of(context).pop(_controller.text.trim());
  }
}

// ---------------------------------------------------------------------------- delete account
class _DeleteAccountCard extends ConsumerWidget {
  const _DeleteAccountCard();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final online = ref.watch(onlineProvider);
    return Card(
      color: danger.withValues(alpha: 0.04),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: BorderSide(color: danger.withValues(alpha: 0.35))),
      child: Padding(
        padding: EdgeInsets.all(isWebLayout(context) ? 24 : 16),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Delete account', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700, color: danger)),
          const SizedBox(height: 4),
          const Text('Your trips are deleted, you leave shared trips, and your forum posts are kept but anonymised.', style: TextStyle(color: muted, fontSize: 13)),
          const SizedBox(height: 12),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: danger),
            onPressed: online ? () => _delete(context, ref) : null,
            icon: const Icon(Icons.delete_forever_outlined, size: 18),
            label: const Text('Delete my account'),
          ),
        ]),
      ),
    );
  }

  Future<void> _delete(BuildContext context, WidgetRef ref) async {
    final done = await showDialog<bool>(context: context, barrierDismissible: false, builder: (_) => const _DeleteAccountDialog());
    if (done == true) {
      toast('Account deleted');
      await ref.read(authProvider.notifier).logout();
    }
  }
}

class _DeleteAccountDialog extends ConsumerStatefulWidget {
  const _DeleteAccountDialog();

  @override
  ConsumerState<_DeleteAccountDialog> createState() => _DeleteAccountDialogState();
}

class _DeleteAccountDialogState extends ConsumerState<_DeleteAccountDialog> {
  final _password = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (_password.text.isEmpty || _busy) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).delete('/users/me', body: {'password': _password.text});
      if (mounted) Navigator.of(context).pop(true);
    } catch (e) {
      if (mounted) {
        setState(() {
          _busy = false;
          _error = e is ApiException ? (e.fieldError('password') ?? e.message) : errorMessage(e);
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Delete your account?'),
        content: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Text('This cannot be undone. Enter your password to confirm.'),
          const SizedBox(height: 12),
          if (_error != null) Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(_error!, style: const TextStyle(color: danger))),
          TextField(
            controller: _password,
            obscureText: true,
            autofocus: true,
            decoration: const InputDecoration(labelText: 'Password'),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => _submit(),
          ),
        ]),
        actions: [
          TextButton(onPressed: _busy ? null : () => Navigator.of(context).pop(false), child: const Text('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: danger),
            onPressed: (_busy || _password.text.isEmpty) ? null : _submit,
            child: _busy ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)) : const Text('Delete forever'),
          ),
        ],
      );
}
