import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:admin/app/design_tokens.dart';
import 'package:admin/app/theme.dart';
import 'package:admin/ui/core/detail/custom_field_info_row.dart';
import 'package:admin/ui/core/widgets/link_text.dart';
import 'package:admin/ui/core/widgets/party_contact_row.dart';

import '../../../_localization_helper.dart';

/// A web address kept in a custom field opens on a tap
/// (invoiceninja/invoiceninja discussions 13441, 13275).
void main() {
  Future<void> pump(WidgetTester tester, Widget child) => tester.pumpWidget(
    MaterialApp(
      localizationsDelegates: kTestLocalizationsDelegates,
      supportedLocales: kTestSupportedLocales,
      theme: buildInTheme(InTheme.light),
      home: Scaffold(body: child),
    ),
  );

  testWidgets('a web address is a link, anything else is text', (tester) async {
    await pump(
      tester,
      const Column(
        children: [
          CustomFieldInfoRow(label: 'Receipt', value: 'https://example.com/12'),
          CustomFieldInfoRow(label: 'Site', value: 'example.com'),
        ],
      ),
    );
    final link = tester.widget<LinkText>(find.byType(LinkText));
    expect(link.label, 'https://example.com/12');
    expect(link.onTap, isNotNull);
    expect(find.text('example.com'), findsOneWidget);
  });

  testWidgets('and on a contact, whose line keeps its label', (tester) async {
    await pump(
      tester,
      const PartyContactRow(
        name: 'Jane Doe',
        email: 'jane@example.com',
        phone: '',
        actions: [],
        details: [
          (label: 'CRM', value: 'https://crm.example.com/7'),
          (label: 'Department', value: 'Sales'),
        ],
      ),
    );
    final link = tester.widget<LinkText>(
      find.widgetWithText(LinkText, 'CRM: https://crm.example.com/7'),
    );
    expect(link.onTap, isNotNull);
    expect(find.text('Department: Sales'), findsOneWidget);
    expect(find.widgetWithText(LinkText, 'Department: Sales'), findsNothing);
  });
}
