import 'package:admin/data/services/whatsapp/whatsapp_api.dart';
import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/widgets/content_panel.dart';
import 'package:admin/ui/core/widgets/field_label.dart';
import 'package:flutter/services.dart';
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
  static const _savedMask = '••••••••';
  final _form = GlobalKey<FormState>();
  final _values = {for (final id in _ids) id: TextEditingController()};
  final _token = TextEditingController();
  Map<String, dynamic> _connection = {};
  late Future<void> _loaded = _load();
  late Future<Map<String, dynamic>> _catalog = widget.api.get('catalog');
  bool _saving = false;
  Map<String, bool> _flags = {};
  bool get _hasToken => _connection['has_access_token'] == true;
  String get _replacement => _token.text.replaceAll('•', '').trim();
  bool get _clearToken => _hasToken && _token.text.isEmpty;
  bool get _senderChanged =>
      _ids.any((id) => _values[id]!.text.trim() != (_connection[id] ?? ''));
  bool get _canEnable =>
      _replacement.isNotEmpty || (_hasToken && !_clearToken && !_senderChanged);
  bool get _dirty =>
      _senderChanged ||
      _clearToken ||
      _replacement.isNotEmpty ||
      _switches.any((flag) => _flags[flag] != (_connection[flag] == true));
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
    _token.text = _hasToken ? _savedMask : '';
    _flags = {for (final flag in _switches) flag: _connection[flag] == true};
  }

  Future<void> _save() async {
    if (_saving || !_dirty || !_form.currentState!.validate()) return;
    setState(() {
      _saving = true;
      _saveFailed = false;
    });
    try {
      final result = await widget.api.put('connection', {
        for (final id in _ids) id: _values[id]!.text.trim(),
        for (final flag in _switches)
          flag: _flags[flag] == true && (flag != 'enabled' || _canEnable),
        if (_clearToken) 'whatsapp_access_token': null,
        if (_replacement.isNotEmpty) 'whatsapp_access_token': _replacement,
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
            child: ContentPanelCard(
              child: Padding(
                padding: const EdgeInsets.all(20),
                child: Form(
                  key: _form,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 12,
                    children: [
                      for (final id in _ids)
                        LabeledField(
                          label: context.tr('whatsapp_$id'),
                          child: TextFormField(
                            controller: _values[id],
                            enabled: !_saving,
                            keyboardType: TextInputType.number,
                            decoration: InputDecoration(
                              labelText: context.tr('whatsapp_$id'),
                            ),
                            onChanged: (_) => setState(() {}),
                            onFieldSubmitted: (_) => _save(),
                            validator: (value) =>
                                RegExp(
                                  r'^[1-9][0-9]{0,31}$',
                                ).hasMatch(value?.trim() ?? '')
                                ? null
                                : context.tr('whatsapp_invalid_id'),
                          ),
                        ),
                      LabeledField(
                        label: context.tr('whatsapp_token'),
                        child: TextFormField(
                          controller: _token,
                          enabled: !_saving,
                          obscureText: true,
                          enableSuggestions: false,
                          autocorrect: false,
                          decoration: InputDecoration(
                            labelText: context.tr('whatsapp_token'),
                          ),
                          inputFormatters: [
                            TextInputFormatter.withFunction((
                              oldValue,
                              newValue,
                            ) {
                              final text = newValue.text;
                              final replacement = text.replaceAll('•', '');
                              if (replacement.isEmpty || replacement == text) {
                                return newValue;
                              }
                              return TextEditingValue(
                                text: replacement,
                                selection: TextSelection.collapsed(
                                  offset: replacement.length,
                                ),
                              );
                            }),
                          ],
                          onChanged: (_) => setState(() {}),
                          onFieldSubmitted: (_) => _save(),
                        ),
                      ),
                      for (final flag in _switches)
                        SwitchListTile(
                          value:
                              _flags[flag] == true &&
                              (flag != 'enabled' || _canEnable),
                          title: Text(context.tr('whatsapp_$flag')),
                          onChanged:
                              _saving || (!_canEnable && flag == 'enabled')
                              ? null
                              : (value) => setState(() => _flags[flag] = value),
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
                          onPressed: _saving || !_dirty ? null : _save,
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
                          if (snapshot.connectionState !=
                              ConnectionState.done) {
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
                                  subtitle: Text(
                                    item['language'] as String? ?? '',
                                  ),
                                  trailing: Text(
                                    item['status'] as String? ?? '',
                                  ),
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
          ),
        ),
      );
    },
  );
}
