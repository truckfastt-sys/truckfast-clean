import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:truckfastapp/services/firestore_paths.dart';

/// Writes documents in the exact payload format expected by the
/// Firebase Extension "Trigger Email" (ext-firestore-send-email-*).
///
/// By default, the extension watches the `mail` collection.
/// If your extension was configured to watch another collection,
/// update [FirestorePaths.mailOutbox].
class EmailOutboxService {
  EmailOutboxService(this._db);
  final FirebaseFirestore _db;

  Future<DocumentReference<Map<String, dynamic>>> enqueueTextEmail({
    required String to,
    required String subject,
    required String text,
    String? from,
    Map<String, String>? headers,
    Map<String, dynamic>? template,
  }) async {
    return _enqueue(
      to: to,
      subject: subject,
      text: text,
      html: null,
      from: from,
      headers: headers,
      template: template,
    );
  }

  Future<DocumentReference<Map<String, dynamic>>> enqueueHtmlEmail({
    required String to,
    required String subject,
    required String html,
    String? from,
    Map<String, String>? headers,
    Map<String, dynamic>? template,
  }) async {
    return _enqueue(
      to: to,
      subject: subject,
      text: null,
      html: html,
      from: from,
      headers: headers,
      template: template,
    );
  }

  Future<DocumentReference<Map<String, dynamic>>> _enqueue({
    required String to,
    required String subject,
    required String? text,
    required String? html,
    required String? from,
    required Map<String, String>? headers,
    required Map<String, dynamic>? template,
  }) async {
    if (to.trim().isEmpty) throw ArgumentError('to is empty');
    if (subject.trim().isEmpty) throw ArgumentError('subject is empty');
    if ((text == null || text.trim().isEmpty) && (html == null || html.trim().isEmpty)) {
      throw ArgumentError('Either text or html must be provided');
    }

    final payload = <String, dynamic>{
      // `to` can be String or List<String>. We'll use String to keep it simple.
      'to': to.trim(),
      // The extension expects message.subject + message.text or message.html
      'message': <String, dynamic>{
        'subject': subject.trim(),
        if (text != null && text.trim().isNotEmpty) 'text': text,
        if (html != null && html.trim().isNotEmpty) 'html': html,
        if (from != null && from.trim().isNotEmpty) 'from': from.trim(),
        if (headers != null && headers.isNotEmpty) 'headers': headers,
      },
      // Helpful metadata for debugging/ordering.
      'createdAt': FieldValue.serverTimestamp(),
      if (template != null && template.isNotEmpty) 'template': template,
    };

    try {
      return await _db.collection(FirestorePaths.mailOutbox).add(payload);
    } catch (e) {
      debugPrint('EmailOutboxService: failed to enqueue email in ${FirestorePaths.mailOutbox}: $e');
      rethrow;
    }
  }
}
