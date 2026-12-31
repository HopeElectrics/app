import 'package:admin/data/services/whatsapp/whatsapp_api.dart';
import 'package:admin/l10n/localization.dart';
import 'package:material_ui/material_ui.dart';

class WhatsAppSettings extends StatefulWidget {
  const WhatsAppSettings({super.key, required this.api});

  final WhatsAppApi api;

  @override
  State<WhatsAppSettings> createState() => _WhatsAppSettingsState();
}

class _WhatsAppSettingsState extends State<WhatsAppSettings> {
  static const _ids = ['app_id', 'waba_id', 'phone_number_id'];
  static const _switches = [
    'enabled',
    'planner_invites',
    'planner_reminders',
    'planner_cancellations',
  ];
  final _form = GlobalKey<FormState>();
  final _values = {for (final id in _ids) id: TextEditingController()};
  final _token = TextEditingController();
  Map<String, dynamic> _connection = {};
  late Future<void> _loaded = _load();
  late Future<Map<String, dynamic>> _catalog = widget.api.get('catalog');
  bool _saving = false;
  bool _clearToken = false;
  bool _saveFailed = false;

  Future<void> _load() async {
    final result = await widget.api.get('connection');
    if (!mounted) return;
    _apply(result);
  }

  void _apply(Map<String, dynamic> result) {
    _connection = result['data'] as Map<String, dynamic>;
    for (final id in _ids) {
      _values[id]!.text = _connection[id] as String? ?? '';
    }
    _token.clear();
    _clearToken = false;
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      final result = await widget.api.put('connection', {
        for (final id in _ids) id: _values[id]!.text.trim(),
        for (final flag in _switches) flag: _connection[flag] == true,
        if (_clearToken) 'whatsapp_access_token': null,
        if (!_clearToken && _token.text.isNotEmpty)
          'whatsapp_access_token': _token.text,
      });
      if (!mounted) return;
      setState(() {
        _apply(result);
        _catalog = widget.api.get('catalog');
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(context.tr('whatsapp_saved'))));
    } catch (_) {
      if (mounted) setState(() => _saveFailed = true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  void dispose() {
    for (final controller in _values.values) {
      controller.dispose();
    }
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<void>(
    future: _loaded,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const Center(child: CircularProgressIndicator());
      }
      if (snapshot.hasError) {
        return Center(
          child: TextButton(
            onPressed: () => setState(() => _loaded = _load()),
            child: Text(context.tr('whatsapp_load_error')),
          ),
        );
      }
      return SingleChildScrollView(
        padding: const EdgeInsets.all(24),
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 720),
            child: Form(
              key: _form,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                spacing: 12,
                children: [
                  for (final id in _ids)
                    TextFormField(
                      controller: _values[id],
                      enabled: !_saving,
                      keyboardType: TextInputType.number,
                      decoration: InputDecoration(
                        labelText: context.tr('whatsapp_$id'),
                      ),
                      validator: (value) =>
                          RegExp(
                            r'^[1-9][0-9]{0,31}$',
                          ).hasMatch(value?.trim() ?? '')
                          ? null
                          : context.tr('whatsapp_invalid_id'),
                    ),
                  TextFormField(
                    controller: _token,
                    enabled: !_clearToken && !_saving,
                    obscureText: true,
                    enableSuggestions: false,
                    autocorrect: false,
                    decoration: InputDecoration(
                      labelText: context.tr('whatsapp_token'),
                      helperText: context.tr(
                        _connection['has_access_token'] == true
                            ? 'whatsapp_token_saved'
                            : 'whatsapp_token_missing',
                      ),
                    ),
                  ),
                  if (_connection['has_access_token'] == true)
                    CheckboxListTile(
                      value: _clearToken,
                      title: Text(context.tr('whatsapp_clear_token')),
                      onChanged: _saving
                          ? null
                          : (value) => setState(() {
                              _clearToken = value == true;
                              if (_clearToken) _connection['enabled'] = false;
                            }),
                    ),
                  for (final flag in _switches)
                    SwitchListTile(
                      value: _connection[flag] == true,
                      title: Text(context.tr('whatsapp_$flag')),
                      onChanged: _saving || (_clearToken && flag == 'enabled')
                          ? null
                          : (value) =>
                                setState(() => _connection[flag] = value),
                    ),
                  if (_saveFailed)
                    Text(
                      context.tr('whatsapp_save_error'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  Align(
                    alignment: AlignmentDirectional.centerEnd,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      child: Text(context.tr('save')),
                    ),
                  ),
                  const Divider(),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          context.tr('whatsapp_templates'),
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      IconButton(
                        tooltip: context.tr('whatsapp_refresh'),
                        onPressed: () => setState(
                          () => _catalog = widget.api.get('catalog'),
                        ),
                        icon: const Icon(Icons.refresh),
                      ),
                    ],
                  ),
                  FutureBuilder<Map<String, dynamic>>(
                    future: _catalog,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const LinearProgressIndicator();
                      }
                      if (snapshot.hasError) {
                        return Text(context.tr('whatsapp_load_error'));
                      }
                      final data = snapshot.data!;
                      final expires = DateTime.tryParse(
                        data['expires_at'] as String? ?? '',
                      );
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          if (expires == null ||
                              !expires.isAfter(DateTime.now()))
                            Text(context.tr('whatsapp_catalog_stale')),
                          for (final item in data['data'] as List)
                            ListTile(
                              title: Text(item['name'] as String? ?? ''),
                              subtitle: Text(item['language'] as String? ?? ''),
                              trailing: Text(item['status'] as String? ?? ''),
                            ),
                        ],
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    },
  );
}
