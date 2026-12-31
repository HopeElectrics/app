import 'package:admin/ui/core/utils/save_bytes.dart';

import 'package:admin/app/services.dart';
import 'package:admin/data/services/whatsapp/whatsapp_api.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/widgets/client_picker_field.dart';
import 'package:admin/ui/features/whatsapp/whatsapp_message_tile.dart';
import 'package:admin/ui/features/whatsapp/whatsapp_settings.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

class WhatsAppScreen extends StatelessWidget {
  const WhatsAppScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final services = context.read<Services>();
    return ValueListenableBuilder(
      valueListenable: services.auth.session,
      builder: (context, session, _) {
        final company = session?.currentCompany;
        final companyId = session?.currentCompanyId;
        if (company == null || companyId == null) {
          return const SizedBox.shrink();
        }
        final identity = (
          session!.baseUrl,
          session.accountId,
          session.userId,
          companyId,
        );
        return _CompanyInbox(
          key: ValueKey((identity, company.isAdmin || company.isOwner)),
          companyId: companyId,
          admin: company.isAdmin || company.isOwner,
          api: WhatsAppApi(services.apiClient, () {
            final active = services.auth.session.value;
            return active != null &&
                services.auth.credentials.value?.companyId == companyId &&
                (
                      active.baseUrl,
                      active.accountId,
                      active.userId,
                      active.currentCompanyId,
                    ) ==
                    identity;
          }),
        );
      },
    );
  }
}

class _CompanyInbox extends StatefulWidget {
  const _CompanyInbox({
    super.key,
    required this.api,
    required this.companyId,
    required this.admin,
  });

  final WhatsAppApi api;
  final String companyId;
  final bool admin;

  @override
  State<_CompanyInbox> createState() => _CompanyInboxState();
}

class _CompanyInboxState extends State<_CompanyInbox> {
  int _revision = 0;
  Map<String, dynamic>? _contact;

  Future<void> _review(Map<String, dynamic> item) async {
    final linked = await showDialog<bool>(
      context: context,
      builder: (_) => _ReviewDialog(
        api: widget.api,
        companyId: widget.companyId,
        item: item,
      ),
    );
    if (mounted && linked == true) setState(() => _revision++);
  }

  String _name(Map<String, dynamic> item) {
    final contact = item['contact_name'] as String? ?? '';
    return contact.isEmpty ? item['client_name'] as String? ?? '' : contact;
  }

  String _path(Map<String, dynamic> item) =>
      'clients/${item['client_id']}/contacts/${item['contact_id']}';

  @override
  Widget build(BuildContext context) {
    final contact = _contact;
    if (contact != null) {
      final path = _path(contact);
      return DefaultTabController(
        length: 2,
        child: Scaffold(
          appBar: AppBar(
            leading: BackButton(
              onPressed: () => setState(() => _contact = null),
            ),
            title: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(_name(contact)),
                if (_name(contact) != contact['client_name'])
                  Text(
                    contact['client_name'] as String? ?? '',
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
              ],
            ),
            actions: [
              if (contact['can_edit'] == true)
                IconButton(
                  icon: const Icon(Icons.contact_phone_outlined),
                  tooltip: context.tr('whatsapp_consent'),
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => _ConsentDialog(api: widget.api, path: path),
                  ),
                ),
            ],
            bottom: TabBar(
              tabs: [
                Tab(text: context.tr('whatsapp_incoming')),
                Tab(text: context.tr('whatsapp_bot_activity')),
              ],
            ),
          ),
          body: TabBarView(
            children: [
              _InboxPage(
                api: widget.api,
                path: '$path/inbox',
                markRead: true,
                item: (context, item) => WhatsAppMessageTile(
                  message: item,
                  onDownload: (name) async {
                    final save = bytesSaver(context);
                    final bytes = await widget.api.download(
                      '$path/inbox/${item['id']}/attachment',
                    );
                    if (mounted && identical(_contact, contact)) {
                      await save(fileName: name, bytes: bytes);
                    }
                  },
                ),
              ),
              _InboxPage(
                api: widget.api,
                path: '$path/inbox/outgoing',
                item: _message,
              ),
            ],
          ),
        ),
      );
    }
    return DefaultTabController(
      length: widget.admin ? 3 : 1,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('whatsapp_title')),
          bottom: widget.admin
              ? TabBar(
                  tabs: [
                    Tab(text: context.tr('whatsapp_inbox')),
                    Tab(text: context.tr('whatsapp_unassigned')),
                    Tab(text: context.tr('settings')),
                  ],
                )
              : null,
        ),
        body: TabBarView(
          children: [
            _InboxPage(
              key: ValueKey(('inbox', _revision)),
              api: widget.api,
              path: 'inbox',
              item: (context, item) => ListTile(
                title: Text(_name(item)),
                subtitle: Text(item['client_name'] as String? ?? ''),
                trailing: switch (item['unread_count']) {
                  final int count when count > 0 => Semantics(
                    label: context.tr('whatsapp_unread_count', {
                      'count': '$count',
                    }),
                    excludeSemantics: true,
                    child: Badge.count(count: count),
                  ),
                  _ => const Icon(Icons.chevron_right),
                },
                onTap: () => setState(() => _contact = item),
              ),
              action: OutlinedButton.icon(
                icon: const Icon(Icons.search),
                label: Text(context.tr('whatsapp_find_contact')),
                onPressed: () async {
                  final selected = await showDialog<Map<String, dynamic>>(
                    context: context,
                    builder: (_) => _ReviewDialog(
                      api: widget.api,
                      companyId: widget.companyId,
                    ),
                  );
                  if (mounted && selected != null) {
                    setState(() => _contact = selected);
                  }
                },
              ),
            ),
            if (widget.admin) ...[
              _InboxPage(
                key: ValueKey(('unassigned', _revision)),
                api: widget.api,
                path: 'inbox/unassigned',
                item: (context, item) => ListTile(
                  title: Text(
                    item['body'] as String? ??
                        context.tr('whatsapp_message_type'),
                  ),
                  subtitle: Text(
                    item['phone'] as String? ??
                        context.tr('whatsapp_unknown_number'),
                  ),
                  trailing: item['phone'] == null
                      ? null
                      : TextButton(
                          onPressed: () => _review(item),
                          child: Text(context.tr('whatsapp_link_contact')),
                        ),
                ),
              ),
              WhatsAppSettings(api: widget.api),
            ],
          ],
        ),
      ),
    );
  }

  Widget _message(BuildContext context, Map<String, dynamic> item) =>
      WhatsAppMessageTile(message: item);
}

class _InboxPage extends StatefulWidget {
  const _InboxPage({
    super.key,
    required this.api,
    required this.path,
    required this.item,
    this.action,
    this.markRead = false,
  });

  final WhatsAppApi api;
  final String path;
  final Widget Function(BuildContext, Map<String, dynamic>) item;
  final Widget? action;
  final bool markRead;

  @override
  State<_InboxPage> createState() => _InboxPageState();
}

class _InboxPageState extends State<_InboxPage> {
  final List<Map<String, dynamic>> _items = [];
  String? _cursor;
  bool _busy = false;
  bool _error = false;

  @override
  void initState() {
    super.initState();
    _load(reset: true);
  }

  Future<void> _load({bool reset = false}) async {
    if (_busy) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      final result = await widget.api.get(
        widget.path,
        cursor: reset ? null : _cursor,
      );
      if (!mounted) return;
      final page = (result['data'] as List).cast<Map<String, dynamic>>();
      setState(() {
        if (reset) _items.clear();
        _items.addAll(page);
        _cursor = result['next_cursor'] as String?;
      });
      if (widget.markRead && reset && page.isNotEmpty) {
        await widget.api.put('${widget.path}/read', {
          'message_id': page.first['id'],
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => ListView(
    padding: const EdgeInsets.all(16),
    children: [
      Row(
        children: [
          if (widget.action != null) widget.action!,
          const Spacer(),
          IconButton(
            tooltip: context.tr('whatsapp_refresh'),
            onPressed: _busy ? null : () => _load(reset: true),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      if (_busy) const LinearProgressIndicator(),
      if (_error) Text(context.tr('whatsapp_load_error')),
      if (!_busy && !_error && _items.isEmpty)
        Padding(
          padding: const EdgeInsets.all(16),
          child: Text(context.tr('whatsapp_inbox_empty')),
        ),
      for (final item in _items)
        KeyedSubtree(
          key: ValueKey(item['id'] ?? item['contact_id']),
          child: widget.item(context, item),
        ),
      if (_cursor != null)
        TextButton(
          onPressed: _busy ? null : _load,
          child: Text(context.tr('whatsapp_load_more')),
        ),
    ],
  );
}

class _ReviewDialog extends StatefulWidget {
  const _ReviewDialog({required this.api, required this.companyId, this.item});

  final WhatsAppApi api;
  final String companyId;
  final Map<String, dynamic>? item;

  @override
  State<_ReviewDialog> createState() => _ReviewDialogState();
}

class _ReviewDialogState extends State<_ReviewDialog> {
  String _clientId = '';
  Future<Map<String, dynamic>>? _contacts;
  bool _busy = false;
  bool _error = false;

  Future<void> _choose(Map<String, dynamic> contact) async {
    if (_busy || !widget.api.isCurrentCompany()) return;
    if (widget.item == null) {
      Navigator.pop(context, contact);
      return;
    }
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      final path =
          'clients/${contact['client_id']}/contacts/${contact['contact_id']}';
      await widget.api.put('$path/inbox/${widget.item!['id']}', {});
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (mounted) {
        setState(() {
          _error = true;
          _busy = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(
      context.tr(
        widget.item == null ? 'whatsapp_find_contact' : 'whatsapp_link_contact',
      ),
    ),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ClientPickerField(
              companyId: widget.companyId,
              selectedClientId: _clientId,
              label: context.tr('client'),
              enabled: !_busy,
              onSelected: (client) => setState(() {
                _clientId = client?.id ?? '';
                _contacts = client == null
                    ? null
                    : widget.api.get('inbox/clients/${client.id}/contacts');
                _error = false;
              }),
            ),
            if (_contacts != null)
              FutureBuilder<Map<String, dynamic>>(
                future: _contacts,
                builder: (context, snapshot) {
                  if (snapshot.connectionState != ConnectionState.done ||
                      _busy) {
                    return const LinearProgressIndicator();
                  }
                  if (snapshot.hasError) {
                    return Text(context.tr('whatsapp_load_error'));
                  }
                  return Column(
                    children: [
                      for (final contact
                          in (snapshot.data!['data'] as List)
                              .cast<Map<String, dynamic>>())
                        ListTile(
                          title: Text(contact['contact_name'] as String? ?? ''),
                          onTap: () => _choose(contact),
                        ),
                    ],
                  );
                },
              ),
            if (_error) Text(context.tr('whatsapp_link_error')),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: Text(context.tr('cancel')),
      ),
    ],
  );
}

class _ConsentDialog extends StatefulWidget {
  const _ConsentDialog({required this.api, required this.path});

  final WhatsAppApi api;
  final String path;

  @override
  State<_ConsentDialog> createState() => _ConsentDialogState();
}

class _ConsentDialogState extends State<_ConsentDialog> {
  final _phone = TextEditingController();
  late Future<Map<String, dynamic>> _recipients = widget.api.get(
    '${widget.path}/recipients',
  );
  bool _optedIn = false;
  bool _busy = false;
  bool _error = false;

  @override
  void dispose() {
    _phone.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (_busy || _phone.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = false;
    });
    try {
      await widget.api.put('${widget.path}/consent', {
        'phone': _phone.text.trim(),
        'opted_in': _optedIn,
      });
      if (mounted) {
        setState(() {
          _phone.clear();
          _optedIn = false;
          _recipients = widget.api.get('${widget.path}/recipients');
        });
      }
    } catch (_) {
      if (mounted) setState(() => _error = true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('whatsapp_consent')),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            FutureBuilder<Map<String, dynamic>>(
              future: _recipients,
              builder: (context, snapshot) {
                if (snapshot.connectionState != ConnectionState.done) {
                  return const LinearProgressIndicator();
                }
                if (snapshot.hasError) {
                  return Text(context.tr('whatsapp_load_error'));
                }
                return Column(
                  children: [
                    for (final record in snapshot.data!['data'] as List)
                      ListTile(
                        title: Text(record['phone'] as String),
                        subtitle: Text(
                          context.tr(
                            record['opted_in'] == true
                                ? 'whatsapp_opted_in'
                                : 'whatsapp_opted_out',
                          ),
                        ),
                        onTap: _busy
                            ? null
                            : () => setState(() {
                                _phone.text = record['phone'] as String;
                                _optedIn = record['opted_in'] == true;
                              }),
                      ),
                  ],
                );
              },
            ),
            TextField(
              controller: _phone,
              enabled: !_busy,
              keyboardType: TextInputType.phone,
              decoration: InputDecoration(
                labelText: context.tr('whatsapp_phone'),
              ),
            ),
            CheckboxListTile(
              title: Text(context.tr('whatsapp_opted_in')),
              value: _optedIn,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _optedIn = value == true),
            ),
            if (_error) Text(context.tr('whatsapp_save_error')),
          ],
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context),
        child: Text(context.tr('close')),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: Text(context.tr('save')),
      ),
    ],
  );
}
