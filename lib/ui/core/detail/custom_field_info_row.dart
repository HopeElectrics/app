import 'dart:async';

import 'package:flutter/widgets.dart';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/ui/core/utils/external_url.dart';
import 'package:admin/ui/core/widgets/detail_info_row.dart';
import 'package:admin/ui/core/widgets/link_text.dart';
import 'package:admin/utils/url_safety.dart';

/// One of `customFieldDetailRows` as a record's row. A web address opens on a
/// tap (invoiceninja/invoiceninja discussions 13441 and 13275: a link to a
/// receipt kept elsewhere, or to the client in a CRM); anything else is a
/// plain value.
class CustomFieldInfoRow extends StatelessWidget {
  const CustomFieldInfoRow({
    super.key,
    required this.label,
    required this.value,
  });

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final url = webAddressOf(value);
    return DetailInfoRow(
      label: label,
      value: value,
      onTap: url == null
          ? null
          : () => unawaited(openExternalUrl(context, url)),
    );
  }
}

/// [value] as a link that opens it, or null when it is not a web address
/// ([webAddressOf]): the same rule for a row that is not a [DetailInfoRow].
/// [text] is what the link reads, [value] itself by default.
Widget? webAddressLink(
  BuildContext context,
  String value, {
  String? text,
  TextStyle? style,
}) {
  final url = webAddressOf(value);
  if (url == null) return null;
  return LinkText(
    label: text ?? value,
    style: style,
    color: context.inTheme.accentInk,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
    underlineAtRest: linkNeedsAtRestCue,
    onTap: () => unawaited(openExternalUrl(context, url)),
  );
}
