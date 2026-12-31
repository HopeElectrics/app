import 'dart:typed_data';

import 'package:admin/data/services/api_client.dart';
import 'package:uuid/uuid.dart';

class WhatsAppApi {
  const WhatsAppApi(this.client, this.isCurrentCompany);

  final ApiClient client;
  final bool Function() isCurrentCompany;
  static const root = '/api/v1/whatsapp';

  Future<Map<String, dynamic>> get(String path, {String? cursor}) async {
    _checkCompany();
    final result = await client.getOneWithQuery(
      '$root/$path',
      query: {if (cursor != null) 'cursor': cursor},
    );
    _checkCompany();
    return result as Map<String, dynamic>;
  }

  // This online settings/association action keeps credentials and message
  // content out of the local store and the general-purpose mutation queue.
  Future<Map<String, dynamic>> put(
    String path,
    Map<String, dynamic> body,
  ) async {
    _checkCompany();
    final result = await client.mutate(
      method: 'PUT',
      path: '$root/$path',
      idempotencyKey: const Uuid().v4(),
      body: body,
    );
    _checkCompany();
    return result as Map<String, dynamic>;
  }

  Future<Uint8List> download(String path) async {
    _checkCompany();
    final bytes = await client.getRaw(
      '$root/$path',
      readOnly: true,
      expectedContentType: 'application/octet-stream',
    );
    _checkCompany();
    return bytes;
  }

  void _checkCompany() {
    if (!isCurrentCompany()) throw StateError('The active company changed.');
  }
}
