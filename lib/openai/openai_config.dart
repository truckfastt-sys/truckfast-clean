import 'package:flutter/foundation.dart';
import 'dart:convert';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:http/http.dart' as http;

/// Centralized OpenAI client. All OpenAI related code must live in this file.
/// API configuration is provided via environment at runtime.
/// Do NOT append paths like v1/chat/completions to the endpoint; use it directly.
const String apiKey = String.fromEnvironment('OPENAI_PROXY_API_KEY');
const String endpoint = String.fromEnvironment('OPENAI_PROXY_ENDPOINT');

class OpenAIClient {
  OpenAIClient();

  /// Diagnostics from the most recent generation attempt.
  /// - `openai_text` / `openai_vision` when the model answered
  /// - `template` when we had to fall back
  String? lastUsed;

  /// Optional reason when `lastUsed == 'template'` (e.g. `missing_key`, `http_404`).
  String? lastReason;

  /// Generates a compelling Portuguese description for a marketplace listing.
  /// Returns plain text. Throws on error.
  Future<String> generateListingDescription({
    required String title,
    required String category,
    required String condition,
    double? price,
    String? extraNotes,
    String? imageUrlOrDataUrl,
  }) async {
    final key = apiKey.trim();
    final url = endpoint.trim();

    // Preferred path: call Firebase callable function so the OpenAI key stays server-side.
    // This also avoids requiring --dart-define in the runtime environment.
    try {
      final callable = FirebaseFunctions.instanceFor(region: 'southamerica-east1').httpsCallable('generateListingDescription');
      final result = await callable.call(<String, Object?>{
        'title': title,
        'category': category,
        'condition': condition,
        'price': price,
        'extraNotes': extraNotes,
        'imageUrlOrDataUrl': imageUrlOrDataUrl,
      });

      final data = result.data;
      if (data is Map) {
        final text = data['text'];
        final used = data['used'];
        if (text is String && text.trim().isNotEmpty) {
          lastUsed = (used is String && used.isNotEmpty) ? used : 'firebase_callable';
          lastReason = null;
          return text.trim();
        }
      }

      lastUsed = 'template';
      lastReason = 'callable_empty_response';
      debugPrint('OpenAI(callable): empty response data=${result.data}');
      return _basicTemplate(title: title, category: category, condition: condition, price: price, extraNotes: extraNotes);
    } catch (e) {
      // Fall back to client-side proxy env vars (if configured) or local template.
      debugPrint('OpenAI(callable): failed, falling back. error=$e');
    }

    // Safe fallback when env is not configured in the publish/run environment.
    if (key.isEmpty || url.isEmpty) {
      lastUsed = 'template';
      lastReason = key.isEmpty ? 'missing_key' : 'missing_endpoint';
      debugPrint('OpenAI: missing env vars used=template reason=$lastReason');
      return _basicTemplate(title: title, category: category, condition: condition, price: price, extraNotes: extraNotes);
    }

    final prompt = _buildPrompt(title: title, category: category, condition: condition, price: price, extraNotes: extraNotes);
    final hasImage = (imageUrlOrDataUrl ?? '').trim().isNotEmpty;

    try {
      final body = <String, Object?>{
        'model': 'gpt-4o',
        'temperature': 0.6,
        'max_tokens': 280,
        'messages': <Object?>[
          {
            'role': 'system',
            'content':
                'Você é um assistente de marketplace automotivo (pt-BR). Gere descrições claras, profissionais e honestas, sem prometer garantia, sem inventar marcas/modelos/compatibilidade. Evite emojis excessivos (no máximo 1) e não use markdown.',
          },
          {
            'role': 'user',
            'content': hasImage
                ? [
                    {'type': 'text', 'text': prompt},
                    {
                      'type': 'image_url',
                      'image_url': {'url': imageUrlOrDataUrl},
                    },
                  ]
                : prompt,
          },
        ],
      };

      final resp = await http
          .post(Uri.parse(url), headers: <String, String>{
            'Authorization': 'Bearer $key',
            'Content-Type': 'application/json',
          }, body: jsonEncode(body))
          .timeout(const Duration(seconds: 25));

      final decodedBody = utf8.decode(resp.bodyBytes);
      if (resp.statusCode < 200 || resp.statusCode >= 300) {
        lastUsed = 'template';
        lastReason = 'http_${resp.statusCode}';
        debugPrint('OpenAI: http error ${resp.statusCode}: $decodedBody');
        return _basicTemplate(title: title, category: category, condition: condition, price: price, extraNotes: extraNotes);
      }

      final data = jsonDecode(decodedBody);
      final text = (data is Map<String, dynamic>)
          ? (data['choices'] as List?)
              ?.cast<dynamic>()
              .firstWhere((_) => true, orElse: () => null)?['message']?['content']
          : null;

      final content = (text is String) ? text.trim() : '';
      if (content.isEmpty) {
        lastUsed = 'template';
        lastReason = 'empty_response';
        debugPrint('OpenAI: empty content in response: $decodedBody');
        return _basicTemplate(title: title, category: category, condition: condition, price: price, extraNotes: extraNotes);
      }

      lastUsed = hasImage ? 'openai_vision' : 'openai_text';
      lastReason = null;
      return content;
    } catch (e) {
      lastUsed = 'template';
      lastReason = 'exception';
      debugPrint('OpenAI: generation failed: $e');
      return _basicTemplate(title: title, category: category, condition: condition, price: price, extraNotes: extraNotes);
    }
  }

  String _buildPrompt({
    required String title,
    required String category,
    required String condition,
    double? price,
    String? extraNotes,
  }) {
    final buf = StringBuffer();
    buf.writeln('Crie uma descrição curta (5 a 8 linhas) para o anúncio abaixo.');
    buf.writeln('Título: $title');
    buf.writeln('Categoria: $category');
    buf.writeln('Condição: $condition');
    if (price != null && price > 0) buf.writeln('Preço: R\$ ${price.toStringAsFixed(2)}');
    if (extraNotes != null && extraNotes.trim().isNotEmpty) buf.writeln('Observações: ${extraNotes.trim()}');
    buf.writeln('Regras:');
    buf.writeln('- Não invente códigos/compatibilidade se não estiver explícito.');
    buf.writeln('- Cite o que é visível na imagem somente se tiver certeza.');
    buf.writeln('- Inclua um checklist rápido do que o comprador deve confirmar (ex.: compatibilidade, estado, entrega).');
    return buf.toString().trim();
  }

  // Local non-AI fallback: generates a concise, professional description in pt-BR
  String _basicTemplate({
    required String title,
    required String category,
    required String condition,
    double? price,
    String? extraNotes,
  }) {
    final buf = StringBuffer();
    buf.writeln('$title — $category ($condition).');
    buf.writeln('Aplicação: peça indicada para uso em sistemas compatíveis da linha informada. Ideal para oficinas, mecânicos e frotistas.');
    buf.writeln('Destaques: produto inspecionado, pronto para instalação e com procedência.');
    if (price != null && price > 0) {
      buf.writeln('Preço informado: R\$ ${price.toStringAsFixed(2)}.');
    }
    if (extraNotes != null && extraNotes.trim().isNotEmpty) {
      buf.writeln('Observações do vendedor: ${extraNotes.trim()}');
    }
    buf.writeln('Recomendação: verifique compatibilidade por código/ano antes da compra.');
    return buf.toString().trim();
  }

}

