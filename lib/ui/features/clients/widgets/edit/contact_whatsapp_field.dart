import 'package:admin/app/design_tokens.dart';
import 'package:admin/data/services/whatsapp/whatsapp_api.dart';
import 'package:admin/l10n/localization.dart';
import 'package:material_ui/material_ui.dart';

class ContactWhatsAppField extends StatefulWidget {
  const ContactWhatsAppField({
    super.key,
    required this.api,
    required this.path,
    required this.phone,
  });

  final WhatsAppApi api;
  final String path;
  final String phone;

  @override
  State<ContactWhatsAppField> createState() => _ContactWhatsAppFieldState();
}

class _ContactWhatsAppFieldState extends State<ContactWhatsAppField> {
  late Future<Map<String, dynamic>> _status = _load();
  bool _saving = false;

  Future<Map<String, dynamic>> _load() async {
    final result = await widget.api.get('${widget.path}/recipients');
    for (final record in result['data'] as List) {
      if (record['phone'] == widget.phone) {
        return Map<String, dynamic>.from(record as Map);
      }
    }
    return {};
  }

  void _reload() => setState(() => _status = _load());

  Future<void> _toggle(bool enabled) async {
    setState(() => _saving = true);
    try {
      await widget.api.put('${widget.path}/consent', {
        'phone': widget.phone,
        'opted_in': enabled,
      });
      if (mounted) _reload();
    } catch (_) {
      if (mounted) {
        ScaffoldMessenger.maybeOf(context)?.showSnackBar(
          SnackBar(content: Text(context.tr('whatsapp_save_error'))),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>>(
    future: _status,
    builder: (context, snapshot) {
      final ready =
          snapshot.connectionState == ConnectionState.done &&
          !snapshot.hasError;
      final enabled = snapshot.data?['opted_in'] == true;
      final confirmed = ready && snapshot.data?['confirmed'] == true;
      return SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: const Text('WhatsApp'),
        value: enabled,
        onChanged: ready && !_saving ? _toggle : null,
        subtitle: ready && (enabled || confirmed)
            ? Text(
                context.tr(
                  confirmed
                      ? 'whatsapp_contact_confirmed'
                      : 'whatsapp_awaiting_reply',
                ),
                style: confirmed
                    ? TextStyle(color: context.inTheme.paid)
                    : null,
              )
            : snapshot.hasError
            ? Text(context.tr('whatsapp_load_error'))
            : null,
        secondary: IconButton(
          tooltip: context.tr('refresh'),
          onPressed: _saving ? null : _reload,
          icon: const Icon(Icons.refresh),
        ),
      );
    },
  );
}
