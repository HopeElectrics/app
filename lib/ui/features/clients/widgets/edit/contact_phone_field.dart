import 'package:admin/l10n/localization.dart';
import 'package:admin/ui/core/edit/entity_edit_field.dart';
import 'package:admin/ui/core/widgets/searchable_dropdown_field.dart';
import 'package:material_ui/material_ui.dart';
import 'package:phone_numbers_parser/metadata.dart';
import 'package:phone_numbers_parser/phone_numbers_parser.dart';

class ContactPhoneField extends StatefulWidget {
  const ContactPhoneField({
    super.key,
    required this.phone,
    required this.onChanged,
  });

  final String phone;
  final ValueChanged<String> onChanged;

  @override
  State<ContactPhoneField> createState() => _ContactPhoneFieldState();
}

class _ContactPhoneFieldState extends State<ContactPhoneField> {
  static final _countries = [
    IsoCode.RO,
    ...IsoCode.values.where(
      (iso) => iso != IsoCode.RO && metadataByIsoCode.containsKey(iso),
    ),
  ];
  static final _plain = RegExp(r'^\+?[0-9\s().-]+$');

  IsoCode? _country;
  String _national = '';
  String? _emitted;

  @override
  void initState() {
    super.initState();
    _read(widget.phone);
  }

  @override
  void didUpdateWidget(covariant ContactPhoneField oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.phone != oldWidget.phone && widget.phone != _emitted) {
      _read(widget.phone);
    }
  }

  void _read(String value) {
    final international = value.startsWith('+') ? _parse(value) : null;
    _country = international?.isoCode;
    _national =
        international?.formatNsn(format: NsnFormat.international) ?? value;
  }

  PhoneNumber? _parse(String value, {IsoCode? country}) {
    if (!_plain.hasMatch(value)) return null;
    try {
      final number = PhoneNumber.parse(value, callerCountry: country);
      return number.isValid() ? number : null;
    } catch (_) {
      return null;
    }
  }

  void _change(String value) {
    final text = value.trim();
    final international = text.startsWith('+');
    final number = _parse(text, country: international ? null : _country);
    setState(() {
      if (international && number != null) {
        _country = number.isoCode;
        _national = number.formatNsn(format: NsnFormat.international);
      } else {
        _national = value;
      }
    });
    final stored = number == null
        ? text
        : '+${number.countryCode}${number.nsn}';
    _emitted = stored;
    widget.onChanged(stored);
  }

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 122,
        child: SearchableDropdownField<IsoCode>(
          key: ValueKey(_country),
          label: context.tr('phone_country_code'),
          items: _countries,
          initialValue: _country,
          displayString: (country) =>
              '${country.name} +${metadataByIsoCode[country]!.countryCode}',
          idOf: (country) => country.name,
          onChanged: (country) {
            _country = country;
            _change(_national);
          },
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: EntityEditField(
          label: context.tr('phone'),
          initial: _national,
          onChanged: _change,
          keyboardType: TextInputType.phone,
          autocorrect: false,
        ),
      ),
    ],
  );
}
