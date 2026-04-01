@JS()
library pagbank_card_encryptor_web;

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:web/web.dart' as web;

import 'package:truckfastapp/services/pagbank_card_encryptor.dart';

@JS('PagSeguro.encryptCard')
external JSAny? _encryptCard(JSAny data);

@JS('globalThis')
external JSObject get _globalThis;

const _pagSeguroSdkUrl = 'https://assets.pagseguro.com.br/checkout-sdk-js/rc/dist/browser/pagseguro.min.js';

JSAny? _getGlobal(String key) {
  try {
    return _globalThis.getProperty(key.toJS);
  } catch (_) {
    return null;
  }
}

bool _hasGlobal(String key) {
  try {
    // `hasProperty` retorna `JSBoolean` no js_interop_unsafe.
    return _globalThis.hasProperty(key.toJS).toDart;
  } catch (_) {
    return false;
  }
}

String? _detectSdkGlobalName() {
  final candidates = <String>['PagSeguro', 'pagSeguro', 'PagBank', 'PagBankSDK'];
  for (final name in candidates) {
    final v = _getGlobal(name);
    if (v is JSObject) {
      try {
        final has = v.hasProperty('encryptCard'.toJS).toDart;
        if (has) return name;
      } catch (_) {
        // ignore
      }
    }
  }
  return null;
}

Future<void> _ensureSdkScriptInjected() async {
  try {
    if (_detectSdkGlobalName() != null) return;

    // Evita reinjetar repetidamente.
    if (_hasGlobal('__pagSeguroSdkInjectAttempted')) {
      final attempted = _getGlobal('__pagSeguroSdkInjectAttempted');
      if (attempted is JSBoolean && attempted.toDart) return;
    }
    _globalThis.setProperty('__pagSeguroSdkInjectAttempted'.toJS, true.toJS);

    // Injeta o <script> usando DOM real (dart:html) para evitar problemas de tipo
    // quando tentamos passar um JSObject em APIs que esperam Node.
    final existing = web.document.querySelector('script[src="$_pagSeguroSdkUrl"]');
    if (existing != null) return;

    // IMPORTANT:
    // Em alguns cenários (dependendo do build / bindings), `ScriptElement()` +
    // `Element.append(...)` pode acabar gerando um objeto que o browser não
    // reconhece como Node, causando:
    //   "Failed to execute 'appendChild' on 'Node': parameter 1 is not of type 'Node'."
    // Criar via `document.createElement('script')` tende a ser o caminho mais
    // compatível.
    final script = web.document.createElement('script') as web.HTMLScriptElement
      ..src = _pagSeguroSdkUrl
      ..async = true
      ..defer = true;

    final completer = Completer<void>();
    void done() {
      if (!completer.isCompleted) completer.complete();
    }

    // package:web doesn't expose Stream-based event listeners like dart:html.
    // We use addEventListener and convert Dart callbacks to JS with .toJS.
    JSFunction? loadFn;
    JSFunction? errorFn;

    loadFn = ((JSAny _) {
      _globalThis.setProperty('__pagSeguroSdkLoaded'.toJS, true.toJS);
      done();
      try {
        script.removeEventListener('load', loadFn);
        script.removeEventListener('error', errorFn);
      } catch (_) {
        // ignore
      }
    }).toJS;

    errorFn = ((JSAny e) {
      final err = e.toString();
      _globalThis.setProperty('__pagSeguroSdkLoadError'.toJS, err.toJS);
      done();
      try {
        script.removeEventListener('load', loadFn);
        script.removeEventListener('error', errorFn);
      } catch (_) {
        // ignore
      }
    }).toJS;

    script.addEventListener('load', loadFn);
    script.addEventListener('error', errorFn);

    if (kDebugMode) {
      debugPrint(
        'PagBankCardEncryptor(web): injecting SDK script. '
        'scriptType=${script.runtimeType} hasHead=${web.document.head != null} hasBody=${web.document.body != null}',
      );
    }

    final parent = web.document.head ?? web.document.body;
    if (parent == null) {
      debugPrint('PagBankCardEncryptor(web): cannot inject SDK script (no head/body)');
      return;
    }

    // Use appendChild via package:web bindings.
    parent.appendChild(script);
    await completer.future.timeout(const Duration(milliseconds: 2000), onTimeout: () {});
  } catch (e) {
    debugPrint('PagBankCardEncryptor(web): failed to inject SDK script: $e');
  }
}

String? _tryJsonStringify(JSAny? jsValue) {
  try {
    final json = _getGlobal('JSON');
    if (json is! JSObject) return null;
    final str = json.callMethod('stringify'.toJS, [jsValue].toJS);
    return str is JSString ? str.toDart : str?.toString();
  } catch (_) {
    return null;
  }
}

Future<bool> _waitForPagSeguroSdk({Duration timeout = const Duration(seconds: 6)}) async {
  await _ensureSdkScriptInjected();
  final started = DateTime.now();
  while (DateTime.now().difference(started) < timeout) {
    try {
      if (_detectSdkGlobalName() != null) return true;
    } catch (_) {
      // ignore
    }
    await Future<void>.delayed(const Duration(milliseconds: 50));
  }
  return false;
}

JSObject _newJsObject() {
  final ctor = _globalThis.getProperty('Object'.toJS);
  if (ctor is JSFunction) return ctor.callAsConstructor<JSObject>();
  throw StateError('JS global Object constructor not found');
}

String? _readString(JSAny? obj, String key) {
  if (obj is! JSObject) return null;
  final v = obj.getProperty(key.toJS);
  if (v is JSString) return v.toDart;
  return v?.toString();
}

bool? _readBool(JSAny? obj, String key) {
  if (obj is! JSObject) return null;
  final v = obj.getProperty(key.toJS);
  if (v is JSBoolean) return v.toDart;
  return null;
}

List<PagBankCardEncryptError> _parseErrors(JSAny? result) {
  final parsed = <PagBankCardEncryptError>[];
  if (result is! JSObject) return parsed;
  final errorsAny = result.getProperty('errors'.toJS);
  if (errorsAny == null) return parsed;

  void addFromObject(JSAny? e) {
    if (e is JSObject) {
      final code = _readString(e, 'code') ?? _readString(e, 'error') ?? '';
      final msg = _readString(e, 'message') ?? _readString(e, 'description') ?? '';
      if (code.isNotEmpty || msg.isNotEmpty) {
        parsed.add(PagBankCardEncryptError(code: code.isEmpty ? 'SDK_ERROR' : code, message: msg.isEmpty ? e.toString() : msg));
      }
      return;
    }

    if (e is JSString) {
      parsed.add(PagBankCardEncryptError(code: 'SDK_ERROR', message: e.toDart));
      return;
    }

    if (e != null) parsed.add(PagBankCardEncryptError(code: 'SDK_ERROR', message: e.toString()));
  }

  if (errorsAny is JSArray) {
    final len = errorsAny.length;
    for (var i = 0; i < len; i++) {
      addFromObject(errorsAny[i]);
    }
  } else {
    addFromObject(errorsAny);
  }

  return parsed;
}

Future<PagBankCardEncryptResult> encryptCard({
  required String publicKey,
  required String holder,
  required String number,
  required String expMonth,
  required String expYear,
  required String securityCode,
}) async {
  try {
    final sdkOk = await _waitForPagSeguroSdk(timeout: const Duration(seconds: 12));
    if (!sdkOk) {
      final sdkGlobal = _detectSdkGlobalName();
      final loadErr = _getGlobal('__pagSeguroSdkLoadError');
      final loaded = _getGlobal('__pagSeguroSdkLoaded');
      bool? online;
      try {
        online = web.window.navigator.onLine;
      } catch (_) {
        online = null;
      }

      String? scriptPresent;
      try {
        final existing = web.document.querySelector('script[src="$_pagSeguroSdkUrl"]');
        scriptPresent = existing == null ? 'no' : 'yes';
      } catch (_) {
        scriptPresent = null;
      }

      final diagnostic = {
        'sdkGlobalDetected': sdkGlobal,
        'loadedFlag': loaded?.toString(),
        'scriptPresent': scriptPresent,
        'online': online?.toString(),
        'loadError': loadErr?.toString(),
      };
      debugPrint('PagBankCardEncryptor(web): SDK_NOT_LOADED diag=$diagnostic');

      return PagBankCardEncryptResult(encryptedCard: null, hasErrors: true, errors: [
        PagBankCardEncryptError(code: 'SDK_NOT_LOADED', message: 'SDK do PagBank não carregou no navegador. Detalhes: $diagnostic'),
      ]);
    }

    final payload = _newJsObject();
    payload.setProperty('publicKey'.toJS, publicKey.toJS);
    payload.setProperty('holder'.toJS, holder.toJS);
    payload.setProperty('number'.toJS, number.toJS);
    payload.setProperty('expMonth'.toJS, expMonth.toJS);
    payload.setProperty('expYear'.toJS, expYear.toJS);
    payload.setProperty('securityCode'.toJS, securityCode.toJS);

    final result = _encryptCard(payload);
    if (result == null) {
      debugPrint('PagBankCardEncryptor(web): encryptCard returned null');
      return const PagBankCardEncryptResult(encryptedCard: null, hasErrors: true, errors: [
        PagBankCardEncryptError(code: 'SDK_NULL_RESULT', message: 'SDK retornou resposta vazia.'),
      ]);
    }

    if (kDebugMode) {
      final rawStr = _tryJsonStringify(result);
      if (rawStr != null) debugPrint('PagBankCardEncryptor(web): raw result json=$rawStr');
    }

    final encryptedStr = _readString(result, 'encryptedCard');
    final hasErr = _readBool(result, 'hasErrors') ?? false;
    final parsedErrors = _parseErrors(result);

    if ((hasErr || (encryptedStr ?? '').trim().isEmpty) && parsedErrors.isEmpty) {
      final raw = _tryJsonStringify(result);
      final msg = raw == null || raw.trim().isEmpty
          ? 'Falha ao criptografar o cartão. Verifique os dados (número, validade e CVV) e tente novamente.'
          : 'Falha ao criptografar. Retorno do SDK: $raw';
      parsedErrors.add(PagBankCardEncryptError(code: 'SDK_ENCRYPT_ERROR', message: msg));
    }

    return PagBankCardEncryptResult(
      encryptedCard: encryptedStr,
      hasErrors: hasErr || (encryptedStr ?? '').trim().isEmpty,
      errors: parsedErrors,
    );
  } catch (e, st) {
    debugPrint('PagBankCardEncryptor(web): failed to encrypt card: $e');
    debugPrint(st.toString());
    return PagBankCardEncryptResult(encryptedCard: null, hasErrors: true, errors: [
      PagBankCardEncryptError(code: 'SDK_EXCEPTION', message: 'Exception no SDK/JS: $e'),
    ]);
  }
}
