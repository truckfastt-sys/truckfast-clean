import 'dart:math';
import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:firebase_auth/firebase_auth.dart' as auth;

/// A handle that exposes the in-flight upload future and a cancel callback.
/// Use [cancel] to abort the upload (best-effort). The [future] completes
/// with the download URL or throws if the upload fails/was cancelled.
class StorageUploadHandle {
  StorageUploadHandle({required this.future, required this.cancel});
  final Future<String> future;
  final void Function() cancel;
}

/// StorageService encapsulates Firebase Storage uploads.
/// It uploads raw image bytes and returns a public download URL.
class StorageService {
  StorageService(this._storage);
  final FirebaseStorage _storage;

  /// Uploads part image bytes to Firebase Storage and returns the download URL.
  /// The path includes the current user's uid (if available) and a timestamp.
  Future<String> uploadPartImage(Uint8List bytes, {String? mimeType}) async {
    final uid = auth.FirebaseAuth.instance.currentUser?.uid ?? 'anon';
    final ext = _extFromMime(mimeType);
    final filename = _uniqueFilename(ext);
    final ref = _storage.ref().child('parts').child(uid).child(filename);

    try {
      // Add explicit content type and disable aggressive caching for web
      // This helps avoid the browser showing a previous image due to CDN/cache layers
      final metadata = SettableMetadata(
        contentType: mimeType ?? 'image/jpeg',
        cacheControl: 'public, max-age=0, no-cache, no-store, must-revalidate',
      );
      final uploadTask = ref.putData(bytes, metadata);

      // Progress logs for debugging long-running uploads
      final sub = uploadTask.snapshotEvents.listen((event) {
        final transferred = event.bytesTransferred;
        final total = event.totalBytes;
        final pct = total > 0 ? ((transferred / total) * 100).toStringAsFixed(0) : '?';
        debugPrint('StorageService: uploading ${ref.fullPath} – $transferred/$total bytes ($pct%) state=${event.state}');
      });

      TaskSnapshot snap;
      try {
        snap = await uploadTask.timeout(const Duration(seconds: 60));
      } on TimeoutException catch (_) {
        debugPrint('StorageService: upload timed out for ${ref.fullPath}, attempting cancel');
        try { await uploadTask.cancel(); } catch (_) {}
        // Best-effort cleanup of a possibly partial object
        try { await ref.delete(); } catch (_) {}
        rethrow;
      } finally {
        await sub.cancel();
      }

      final url = await snap.ref.getDownloadURL();
      debugPrint('StorageService: uploaded image to ${snap.ref.fullPath} → urlLen=${url.length}');
      return url;
    } on FirebaseException catch (e) {
      debugPrint('StorageService: upload failed [code=${e.code}] message=${e.message}');
      rethrow;
    } catch (e) {
      debugPrint('StorageService: upload failed (non-Firebase): $e');
      rethrow;
    }
  }

  /// Starts an upload and returns a cancelable handle.
  StorageUploadHandle startUploadPartImage(Uint8List bytes, {String? mimeType, Duration timeout = const Duration(seconds: 60)}) {
    final uid = auth.FirebaseAuth.instance.currentUser?.uid ?? 'anon';
    final ext = _extFromMime(mimeType);
    final filename = _uniqueFilename(ext);
    final ref = _storage.ref().child('parts').child(uid).child(filename);

    final metadata = SettableMetadata(
      contentType: mimeType ?? 'image/jpeg',
      cacheControl: 'public, max-age=0, no-cache, no-store, must-revalidate',
    );

    final uploadTask = ref.putData(bytes, metadata);
    // Progress logs for debugging long-running uploads
    final sub = uploadTask.snapshotEvents.listen((event) {
      final transferred = event.bytesTransferred;
      final total = event.totalBytes;
      final pct = total > 0 ? ((transferred / total) * 100).toStringAsFixed(0) : '?';
      debugPrint('StorageService: uploading ${ref.fullPath} – $transferred/$total bytes ($pct%) state=${event.state}');
    });

    Future<String> future = (() async {
      try {
        final snap = await uploadTask.timeout(timeout);
        final url = await snap.ref.getDownloadURL();
        debugPrint('StorageService: uploaded image to ${snap.ref.fullPath} → urlLen=${url.length}');
        return url;
      } on TimeoutException catch (_) {
        debugPrint('StorageService: upload timed out for ${ref.fullPath}, attempting cancel');
        try { await uploadTask.cancel(); } catch (_) {}
        try { await ref.delete(); } catch (_) {}
        rethrow;
      } on FirebaseException catch (e) {
        debugPrint('StorageService: upload failed [code=${e.code}] message=${e.message}');
        rethrow;
      } catch (e) {
        debugPrint('StorageService: upload failed (non-Firebase): $e');
        rethrow;
      } finally {
        await sub.cancel();
      }
    })();

    void cancel() async {
      try {
        debugPrint('StorageService: cancel requested for ${ref.fullPath}');
        await uploadTask.cancel();
        try { await ref.delete(); } catch (_) {}
      } catch (e) {
        debugPrint('StorageService: cancel failed for ${ref.fullPath}: $e');
      }
    }

    return StorageUploadHandle(future: future, cancel: cancel);
  }

  String _extFromMime(String? mime) {
    switch (mime) {
      case 'image/png':
        return 'png';
      case 'image/webp':
        return 'webp';
      case 'image/jpeg':
      case 'image/jpg':
      default:
        return 'jpg';
    }
  }

  /// Generates a collision-resistant filename to avoid overwriting and CDN confusion
  String _uniqueFilename(String ext) {
    final ms = DateTime.now().millisecondsSinceEpoch;
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    final rand = Random.secure();
    String suffix = List.generate(6, (_) => chars[rand.nextInt(chars.length)]).join();
    return 'p_${ms}_$suffix.$ext';
  }

  /// Salva dados de cliente em formato JSON na pasta perfil/clientes_adm/
  /// Esta pasta é acessível apenas para administradores.
  Future<String> saveClientData(String clientId, Map<String, dynamic> clientData) async {
    try {
      final ref = _storage.ref().child('perfil').child('clientes_adm').child('$clientId.json');
      
      // Converte os dados do cliente para JSON
      final jsonString = const Utf8Encoder().convert(
        const JsonEncoder.withIndent('  ').convert(clientData),
      );
      
      final metadata = SettableMetadata(
        contentType: 'application/json',
        customMetadata: {
          'clientId': clientId,
          'savedAt': DateTime.now().toIso8601String(),
        },
      );
      
      final uploadTask = ref.putData(Uint8List.fromList(jsonString), metadata);
      final snap = await uploadTask;
      final url = await snap.ref.getDownloadURL();
      
      debugPrint('StorageService: dados do cliente $clientId salvos em perfil/clientes_adm/');
      return url;
    } on FirebaseException catch (e) {
      debugPrint('StorageService: falha ao salvar dados do cliente [code=${e.code}] message=${e.message}');
      rethrow;
    } catch (e) {
      debugPrint('StorageService: falha ao salvar dados do cliente: $e');
      rethrow;
    }
  }

  // Pix manual receipt upload removed: Pix is handled via PagBank QR Code only.
}
