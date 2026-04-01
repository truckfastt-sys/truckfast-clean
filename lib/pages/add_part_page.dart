import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/theme.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/models/auction.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:image_picker/image_picker.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:truckfastapp/services/storage_service.dart';
import 'package:image/image.dart' as img;
import 'package:truckfastapp/config/branding.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/openai/openai_config.dart';
import 'package:intl/intl.dart';
import 'package:truckfastapp/config/app_config.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AddPartPage extends StatefulWidget {
  final Part? initial;
  final String? partId; // When opened via deep link on web
  final bool startAsAuction;
  final bool embedded;
  const AddPartPage({super.key, this.initial, this.partId, this.startAsAuction = false, this.embedded = false});

  @override
  State<AddPartPage> createState() => _AddPartPageState();
}

class _AddPartPageState extends State<AddPartPage> {
  final _formKey = GlobalKey<FormState>();
  bool _isAuction = false;
  bool _overrideAuctionEndTime = false;
  DateTime? _manualAuctionEndTime;
  bool _manualAuctionEndUnlockedLocal = false;

  String _fmtDateTime(DateTime dt) {
    final d = dt.day.toString().padLeft(2, '0');
    final m = dt.month.toString().padLeft(2, '0');
    final y = dt.year.toString();
    final h = dt.hour.toString().padLeft(2, '0');
    final min = dt.minute.toString().padLeft(2, '0');
    return '$d/$m/$y $h:$min';
  }
  bool _saving = false;
  bool _loadingPart = false;
  String? _loadError;
  bool _uploadingImage = false;
  Future<String?>? _imageUploadFuture;
  // Guards concurrent image picks/uploads so only the most recent selection wins
  int _imagePickToken = 0;
  StorageUploadHandle? _uploadHandle;
  late final TextEditingController _titleCtrl;
  late final TextEditingController _priceCtrl;
  late final TextEditingController _descCtrl;
  late final TextEditingController _startBidCtrl;
  late final TextEditingController _durationHoursCtrl;
  late final TextEditingController _stockCtrl;
  String _category = 'bombas';
  ItemCondition _condition = ItemCondition.used;
  Uint8List? _imageBytes;
  // Holds the download URL after upload to Storage (or existing image URL)
  String? _imageDataUrl;
  bool _generatingDesc = false;
  // When editing via deep link, we resolve the Part from AppState once
  Part? _resolvedInitial;
  bool _resolvedOnce = false;

  @override
  void initState() {
    super.initState();
    _titleCtrl = TextEditingController(text: widget.initial?.title ?? '');
    _priceCtrl = TextEditingController(
        text: widget.initial != null
            ? NumberFormat('#,##0.00', 'pt_BR').format(widget.initial!.price)
            : '');
    _descCtrl = TextEditingController(text: widget.initial?.description ?? '');
    _category = _mapCategoryToKey(widget.initial?.category) ?? 'bombas';
    // Sanitize against any unexpected value not present in the Dropdown list
    const allowedCats = ['bombas','dosadoras','modulos','chicotes','unidades','sensores','paineis'];
    if (!allowedCats.contains(_category)) {
      debugPrint('AddPartPage:init sanitized invalid category "$_category" -> null');
      _category = 'bombas';
    }
    // Debug: trace category mapping on init
    try {
      if (widget.initial != null) {
        debugPrint('AddPartPage:init initial.category="${widget.initial!.category}" => key="$_category"');
      }
    } catch (_) {}
    _condition = widget.initial?.condition ?? ItemCondition.used;
    _startBidCtrl = TextEditingController(text: '100');
    _durationHoursCtrl = TextEditingController(text: '24');
    _stockCtrl = TextEditingController(text: widget.initial?.stock?.toString() ?? '');
    _isAuction = widget.startAsAuction && widget.initial == null;
    _manualAuctionEndTime = null;
    _overrideAuctionEndTime = false;

    _loadManualAuctionEndLocalUnlock();
  }

  Future<void> _loadManualAuctionEndLocalUnlock() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final v = prefs.getBool('manualAuctionEndUnlocked') ?? false;
      if (!mounted) return;
      setState(() => _manualAuctionEndUnlockedLocal = v);
      debugPrint('AddPartPage: manualAuctionEndUnlocked(local)=$v');
    } catch (e) {
      debugPrint('AddPartPage: failed to load manualAuctionEndUnlocked: $e');
    }
  }

  Future<void> _toggleManualAuctionEndLocalUnlock() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final next = !_manualAuctionEndUnlockedLocal;
      await prefs.setBool('manualAuctionEndUnlocked', next);
      if (!mounted) return;
      setState(() => _manualAuctionEndUnlockedLocal = next);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(next ? 'Encerramento manual (teste) liberado neste aparelho.' : 'Encerramento manual (teste) desativado neste aparelho.'),
      ));
      debugPrint('AddPartPage: manualAuctionEndUnlocked(local) set to $next');
    } catch (e) {
      debugPrint('AddPartPage: failed to toggle manualAuctionEndUnlocked: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível liberar o modo teste.')));
    }
  }

  Future<void> _promptToggleManualAuctionEndUnlock() async {
    if (!mounted) return;
    final next = !_manualAuctionEndUnlockedLocal;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(next ? 'Liberar modo teste?' : 'Desativar modo teste?'),
        content: Text(
          next
              ? 'Isso libera o encerramento manual do leilão neste aparelho (para testes).'
              : 'Isso desativa o encerramento manual neste aparelho.',
        ),
        actions: [
          TextButton(onPressed: () => ctx.pop(false), child: const Text('Cancelar')),
          FilledButton(onPressed: () => ctx.pop(true), child: const Text('Confirmar')),
        ],
      ),
    );
    if (ok == true) await _toggleManualAuctionEndLocalUnlock();
  }

  Future<void> _pickAuctionEndTime(BuildContext context) async {
    final now = DateTime.now();
    final current = (_manualAuctionEndTime ?? now.add(const Duration(minutes: 30)));
    final date = await showDatePicker(
      context: context,
      firstDate: now.subtract(const Duration(days: 1)),
      lastDate: now.add(const Duration(days: 365)),
      initialDate: current,
    );
    if (date == null) return;
    final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(current));
    if (time == null) return;
    final selected = DateTime(date.year, date.month, date.day, time.hour, time.minute);
    if (!mounted) return;
    setState(() => _manualAuctionEndTime = selected);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Resolve initial Part by id (for web deep link) only once
    if (!_resolvedOnce && widget.initial == null && (widget.partId != null && widget.partId!.isNotEmpty)) {
      _resolvedOnce = true;
      _loadPartById(widget.partId!);
    }
  }

  // Auction end is standardized at 21:00 of creation day; explicit pickers were removed.

  @override
  void dispose() {
    // Best-effort cancel any in-flight upload to free resources
    try { _uploadHandle?.cancel(); } catch (_) {}
    _titleCtrl.dispose();
    _priceCtrl.dispose();
    _descCtrl.dispose();
    _startBidCtrl.dispose();
    _durationHoursCtrl.dispose();
    _stockCtrl.dispose();
    super.dispose();
  }

  // === Helper methods moved into the State class ===
  Future<void> _onGenerateDescription() async {
    if (_generatingDesc) return;
    final title = _titleCtrl.text.trim();
    if (title.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Informe o título antes de gerar a descrição.')));
      return;
    }
    // Try to include the image in the AI prompt.
    // IMPORTANT (iOS/TestFlight): do NOT send large base64 blobs to Firebase Functions.
    // Callable payload limits are easy to hit. Prefer an uploaded URL; otherwise, generate without image.
    String? imageForAI;
    try {
      final url = (_imageDataUrl ?? '').trim();
      if (url.isNotEmpty) {
        // If it's a data: URL (inline), keep it only if small enough.
        if (url.startsWith('data:')) {
          if (url.length <= 600 * 1024) {
            imageForAI = url;
          } else {
            debugPrint('AI: inline data URL too large (len=${url.length}), generating without image');
          }
        } else {
          imageForAI = url;
        }
      } else if (_imageBytes != null && _imageBytes!.isNotEmpty) {
        // Build a small JPEG data URL for AI (best-effort). If still too large, skip the image.
        imageForAI = _buildSmallAiDataUrl(_imageBytes!);
      } else {
        final existing = (widget.initial ?? _resolvedInitial)?.imageUrl;
        if (existing != null && existing.isNotEmpty) imageForAI = existing;
      }
    } catch (e) {
      debugPrint('prep imageForAI failed: $e');
    }
    double? price;
    try {
      final raw = _priceCtrl.text.replaceAll('.', '').replaceAll(',', '.');
      final parsed = double.tryParse(raw);
      if (parsed != null && parsed > 0) price = parsed;
    } catch (_) {}
    final categoryReadable = _mapKeyToCategory(_category);
    final conditionReadable = () {
      switch (_condition) {
        case ItemCondition.newPart:
          return 'Novo';
        case ItemCondition.used:
          return 'Usado';
        case ItemCondition.refurbished:
          return 'Recondicionado';
      }
    }();

    setState(() => _generatingDesc = true);
    try {
      debugPrint(
        'Descrição: gerar automaticamente tapped title="${title.replaceAll('\n', ' ')}" category="$categoryReadable" condition="$conditionReadable" hasImage=${(imageForAI ?? '').isNotEmpty}',
      );
      final client = OpenAIClient();
      final text = await client.generateListingDescription(
        title: title,
        category: categoryReadable,
        condition: conditionReadable,
        price: price,
        extraNotes: null,
        imageUrlOrDataUrl: imageForAI,
      );
      debugPrint(
        'Descrição: gerar automaticamente finished used=${client.lastUsed ?? "-"} reason=${client.lastReason ?? "-"} textLen=${text.length}',
      );
      if (!mounted) return;
      _descCtrl.text = text;
      _descCtrl.selection = TextSelection.fromPosition(TextPosition(offset: _descCtrl.text.length));
      final used = client.lastUsed;
      final reason = client.lastReason;
      final diag = (used == null)
          ? ''
          : (reason == null || reason.isEmpty)
              ? ' ($used)'
              : ' ($used — $reason)';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Descrição gerada. Revise antes de publicar.$diag')));
    } catch (e) {
      debugPrint('AI description generation failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível gerar a descrição. Tente novamente.')));
    } finally {
      if (mounted) setState(() => _generatingDesc = false);
    }
  }

  String? _buildSmallAiDataUrl(Uint8List originalBytes) {
    try {
      // If already small, just use it.
      if (originalBytes.lengthInBytes <= 220 * 1024) {
        final b64 = base64Encode(originalBytes);
        return 'data:image/jpeg;base64,$b64';
      }

      final decoded = img.decodeImage(originalBytes);
      if (decoded == null) {
        debugPrint('AI: could not decode image bytes for compression');
        return null;
      }

      // Resize down aggressively for AI context.
      final resized = img.copyResize(decoded, width: decoded.width > decoded.height ? 900 : null, height: decoded.height >= decoded.width ? 900 : null);
      final jpg = img.encodeJpg(resized, quality: 68);

      if (jpg.length > 260 * 1024) {
        // Try an even smaller pass.
        final smaller = img.copyResize(decoded, width: decoded.width > decoded.height ? 720 : null, height: decoded.height >= decoded.width ? 720 : null);
        final jpg2 = img.encodeJpg(smaller, quality: 60);
        if (jpg2.length > 320 * 1024) {
          debugPrint('AI: compressed image still too large for callable (bytes=${jpg2.length}); skipping image');
          return null;
        }
        final b64 = base64Encode(Uint8List.fromList(jpg2));
        return 'data:image/jpeg;base64,$b64';
      }

      final b64 = base64Encode(Uint8List.fromList(jpg));
      return 'data:image/jpeg;base64,$b64';
    } catch (e) {
      debugPrint('AI: build small data url failed: $e');
      return null;
    }
  }
  Future<void> _loadPartById(String id) async {
    setState(() {
      _loadingPart = true;
      _loadError = null;
    });
    try {
      final state = context.read<AppState>();
      Part? found;
      try {
        found = state.parts.firstWhere((p) => p.id == id);
      } catch (_) {}
      found ??= await state.fetchPartById(id);
      if (found == null) {
        setState(() => _loadError = 'Não encontramos este anúncio (id: $id).');
        return;
      }
      _resolvedInitial = found;
      _titleCtrl.text = found.title;
      _priceCtrl.text = NumberFormat('#,##0.00', 'pt_BR').format(found.price);
      _descCtrl.text = found.description;
      // Garantir que o valor do Dropdown exista nos itens; 'motor' não é um valor válido.
      // Use 'bombas' como fallback padrão, que está presente nos itens do Dropdown.
      _category = _mapCategoryToKey(found.category) ?? 'bombas';
      const allowedCats = ['bombas','dosadoras','modulos','chicotes','unidades','sensores','paineis'];
      if (!allowedCats.contains(_category)) {
        debugPrint('AddPartPage:load sanitized invalid category from data "$_category" -> bombas (raw="${found.category}")');
        _category = 'bombas';
      }
      _condition = found.condition;
      _imageDataUrl = found.imageUrl;
      debugPrint('AddPartPage: loaded part by id=$id imageUrlLen=${_imageDataUrl?.length ?? 0} isNetwork=${(_imageDataUrl ?? '').startsWith('http')} categoryRaw="${found.category}" mappedKey="$_category"');
      _stockCtrl.text = found.stock?.toString() ?? '';
      setState(() {});
    } catch (e) {
      debugPrint('AddPartPage: fetch by id failed ($id): $e');
      setState(() => _loadError = 'Falha ao carregar o anúncio.');
    } finally {
      if (mounted) setState(() => _loadingPart = false);
    }
  }

  Future<void> _onSubmit(BuildContext context, bool isEditing) async {
    if (!_formKey.currentState!.validate()) return;
    if (_uploadingImage && _imageUploadFuture != null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Aguarde o envio da foto terminar…')));
      try {
        final url = await _imageUploadFuture;
        if (url != null && url.isNotEmpty) {
          _imageDataUrl = url;
        }
      } catch (e) {
        debugPrint('AddPartPage: image upload awaited but failed: $e');
      }
    }
    // If we have an inline data URL (fallback preview), try to upload it now.
    // If it still fails (e.g., App Check/CORS), proceed using inline data as a temporary measure.
    if ((_imageDataUrl ?? '').startsWith('data:')) {
      try {
        final decoded = _decodeDataUrl(_imageDataUrl!);
        if (decoded != null) {
          final storage = StorageService(FirebaseStorage.instance);
          debugPrint('AddPartPage: re-uploading inline image before submit (bytes=${decoded.bytes.length})');
          final url = await storage.uploadPartImage(decoded.bytes, mimeType: decoded.mime);
          _imageDataUrl = url;
        } else {
          debugPrint('AddPartPage: failed to decode inline data URL before submit');
        }
      } catch (e) {
        debugPrint('AddPartPage: re-upload from inline failed, proceeding with inline data: $e');
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Publicando com imagem incorporada temporariamente.')));
        }
        // Continue with inline image
      }
    }
    final isCreating = !isEditing;
    if (isCreating) {
      if (_imageDataUrl == null || _imageDataUrl!.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Adicione uma foto ao anúncio antes de publicar.')));
        return;
      }
      // Allow data: URL as a temporary fallback; it will render in AppImage.
    }
    setState(() => _saving = true);
    try {
      final state = context.read<AppState>();
      final bool isAdmin = state.currentUser.isAdmin;
      final bool canUseManualAuctionEnd = isAdmin || kDebugMode || AppConfig.enableManualAuctionEndForTests || _manualAuctionEndUnlockedLocal;
      debugPrint('AddPartPage: submit start (editing=$isEditing isAuction=$_isAuction) imageUrlLen=${_imageDataUrl?.length ?? -1} imageUrl=${_imageDataUrl ?? '(null)'}');
      if (!isEditing && _isAuction) {
        // Lance inicial fixo em 100
        const double startBid = 100.0;

        // Regra padrão: o leilão encerra sempre às 21:00 do dia da criação.
        // Se criado após as 21:00, encerra às 21:00 do dia seguinte.
        final DateTime now = DateTime.now();
        DateTime _endAt21(DateTime base) {
          final endToday = DateTime(base.year, base.month, base.day, 21, 0);
          return base.isBefore(endToday) ? endToday : endToday.add(const Duration(days: 1));
        }
        final DateTime computedEnd = _endAt21(now);

        // Admin-only (teste): permitir encerramento manual para facilitar QA.
        final bool allowManualEnd = canUseManualAuctionEnd && _overrideAuctionEndTime;
        DateTime resolvedEnd = computedEnd;
        if (allowManualEnd) {
          final manual = _manualAuctionEndTime;
          if (manual == null) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Selecione a data/hora de encerramento do leilão.')));
            }
            setState(() => _saving = false);
            return;
          }
          if (!manual.isAfter(DateTime.now())) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('O encerramento precisa estar no futuro.')));
            }
            setState(() => _saving = false);
            return;
          }
          resolvedEnd = manual;
        }

        // Ensure admin-created auctions are attributed to the brand, not the personal name
        final String auctionSeller = isAdmin
            ? Branding.marketplaceSellerDisplay
            : (state.currentUser.companyName ?? state.currentUser.name);
        final auction = Auction(
          id: 'a${DateTime.now().millisecondsSinceEpoch}',
          title: _titleCtrl.text.trim(),
          description: _descCtrl.text.trim(),
          currentBid: startBid,
          endTime: resolvedEnd,
          imageUrl: _imageDataUrl ?? '',
          sellerName: auctionSeller,
          bidCount: 0,
        );
        debugPrint('AddPartPage: creating auction title="${auction.title}" startBid=${auction.currentBid} endTime=${auction.endTime.toIso8601String()}');
        await state.addAuction(auction);
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Leilão criado com sucesso!')));
        context.pop();
        return;
      }
      final rawPrice = _priceCtrl.text.replaceAll('.', '').replaceAll(',', '.');
      final price = double.parse(rawPrice);
      int? parsedStock;
      if (isAdmin) {
        final s = _stockCtrl.text.trim();
        if (s.isNotEmpty) {
          final n = int.tryParse(s);
          if (n == null || n < 0) {
            if (mounted) {
              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Estoque inválido. Use um número inteiro ≥ 0.')));
            }
            setState(() => _saving = false);
            return;
          }
          parsedStock = n;
        } else {
          parsedStock = null; // ilimitado
        }
      }
      // Preserve existing stock when non-admin is editing
      if (!isAdmin && isEditing) {
        parsedStock = (widget.initial ?? _resolvedInitial)?.stock;
      }
      final part = Part(
        id: isEditing ? (_resolvedInitial?.id ?? widget.initial?.id ?? 'p${DateTime.now().millisecondsSinceEpoch}') : 'p${DateTime.now().millisecondsSinceEpoch}',
        title: _titleCtrl.text.trim(),
        description: _descCtrl.text.trim(),
        price: price,
        imageUrl: _imageDataUrl ?? (isEditing ? (widget.initial?.imageUrl ?? _resolvedInitial?.imageUrl ?? '') : ''),
        // Ensure admin-created marketplace listings are attributed to the brand, not the personal name
        sellerName: isAdmin
            ? Branding.marketplaceSellerDisplay
            : (state.currentUser.companyName ?? state.currentUser.name),
        condition: _condition,
        category: _mapKeyToCategory(_category),
        stock: parsedStock,
      );
      if (isEditing) {
        final isNetwork = (part.imageUrl.startsWith('http'));
        debugPrint('AddPartPage: updating part id=${part.id} title="${part.title}" price=${part.price} imageIsNetwork=$isNetwork imageLen=${part.imageUrl.length} url=${part.imageUrl}');
        await state.updatePart(part);
        debugPrint('AddPartPage: update completed');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Peça atualizada!')));
      } else {
        final isNetwork = (part.imageUrl.startsWith('http'));
        debugPrint('AddPartPage: creating part title="${part.title}" price=${part.price} imageIsNetwork=$isNetwork imageLen=${part.imageUrl.length} url=${part.imageUrl}');
        await state.addPart(part);
        debugPrint('AddPartPage: create completed');
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Anúncio criado com sucesso!')));
      }
      if (!mounted) return;
      context.pop();
    } catch (e) {
      debugPrint('Salvar peça falhou: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível salvar. Tente novamente.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _onPickImage() async {
    try {
      final myToken = ++_imagePickToken;
      final picker = ImagePicker();
      // Always pick the original image and let our compressor handle size/quality.
      // This avoids platform differences (web often ignores imageQuality/maxWidth).
      final xfile = await picker.pickImage(source: ImageSource.gallery);
      if (xfile == null) return;
      Uint8List bytes = await xfile.readAsBytes();
      final mime = xfile.mimeType ?? 'image/jpeg';
      debugPrint('AddPartPage: picked image mime=$mime bytes=${bytes.lengthInBytes} name=${xfile.name}');

      // On web, reject HEIC/HEIF early since browsers can't display them reliably and the image lib can't decode them.
      if (kIsWeb && (mime.contains('heic') || mime.contains('heif'))) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Formato HEIC não é suportado no navegador. Escolha uma foto JPEG ou PNG.')));
        return;
      }

      // Compress/resize adaptively to keep upload snappy and below ~500-600KB.
      try {
        final before = bytes.lengthInBytes;
        final compressed = await _compressImage(bytes, targetMaxDim: 1280, targetMaxKB: 500, preferJpeg: true);
        if (compressed != null) {
          bytes = compressed;
          debugPrint('AddPartPage: compressed OK before=$before after=${bytes.lengthInBytes}');
        } else {
          debugPrint('AddPartPage: compression returned null, keeping original (bytes=$before)');
        }
      } catch (e) {
        debugPrint('compress failed, proceeding with original bytes: $e');
      }
      if (!mounted) return;
      setState(() {
        if (myToken == _imagePickToken) {
          _imageBytes = bytes;
          _imageDataUrl = null;
        } else {
          debugPrint('AddPartPage: stale preview bytes ignored (token=$myToken current=$_imagePickToken)');
        }
      });
      final storage = StorageService(FirebaseStorage.instance);
      final handle = storage.startUploadPartImage(bytes, mimeType: 'image/jpeg', timeout: const Duration(seconds: 75));
      final future = handle.future;
      setState(() {
        if (myToken == _imagePickToken) {
          _uploadingImage = true;
          _imageUploadFuture = future;
          _uploadHandle = handle;
        } else {
          debugPrint('AddPartPage: stale upload skipped (token=$myToken current=$_imagePickToken)');
        }
      });
      String url;
      try {
        url = await future;
      } catch (e) {
        debugPrint('AddPartPage: upload failed for token=$myToken: $e');
        rethrow;
      }
      if (!mounted) return;
      setState(() {
        if (myToken == _imagePickToken) {
          _imageDataUrl = url;
          _imageBytes = null;
          _uploadingImage = false;
          _uploadHandle = null;
          debugPrint('AddPartPage: upload success set image url (token=$myToken) urlLen=${url.length} url=$url');
        } else {
          debugPrint('AddPartPage: upload result ignored (stale token=$myToken current=$_imagePickToken)');
        }
      });
    } catch (e) {
      debugPrint('Image upload failed after pick: $e');
      final fallbackApplied = await _tryFallbackToInline(_imageBytes, mime: 'image/jpeg');
      if (!fallbackApplied) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Não foi possível enviar a foto. Tente novamente.')));
          setState(() {
            _uploadingImage = false;
            _uploadHandle = null;
            _imageUploadFuture = null;
          });
        }
      }
    }
  }

  /// Compresses image bytes aggressively for fast & reliable uploads.
  /// Strategy:
  /// 1) Downscale longest edge to [targetMaxDim].
  /// 2) Encode JPEG, reduce quality until <= [targetMaxKB].
  /// 3) If still too large at quality floor, downscale 15% and retry quality from ~82.
  ///    Keeps going until size target is met or reaches a minimum dimension.
  Future<Uint8List?> _compressImage(Uint8List input, {int targetMaxDim = 1280, int targetMaxKB = 600, bool preferJpeg = true}) async {
    try {
      final decoded = img.decodeImage(input);
      if (decoded == null) return null;
      img.Image curr = decoded;

      // Initial downscale to targetMaxDim on the longest edge
      int longEdge = curr.width >= curr.height ? curr.width : curr.height;
      if (longEdge > targetMaxDim) {
        final scale = targetMaxDim / longEdge;
        final w = (curr.width * scale).round();
        final h = (curr.height * scale).round();
        curr = img.copyResize(curr, width: w, height: h, interpolation: img.Interpolation.average);
      }

      final int maxBytes = targetMaxKB * 1024;
      const int minQuality = 48; // don’t go below this to avoid artifacts
      const int qualityStart = 86;
      const int qualityStep = 7;
      const double downscaleStep = 0.85; // 15% smaller each round if needed
      const int minEdge = 720; // don’t shrink below HD-ish baseline

      Uint8List encodedAtQuality(img.Image image, int q) => Uint8List.fromList(img.encodeJpg(image, quality: q));

      int quality = qualityStart;
      Uint8List out = encodedAtQuality(curr, quality);
      // First quality sweep
      while (out.lengthInBytes > maxBytes && quality > minQuality) {
        quality -= qualityStep;
        out = encodedAtQuality(curr, quality);
      }

      // If still too big, progressively downscale and retry quality sweeps
      while (out.lengthInBytes > maxBytes) {
        final newW = (curr.width * downscaleStep).round();
        final newH = (curr.height * downscaleStep).round();
        if (newW < minEdge && newH < minEdge) {
          // We’ve reached our minimum size — return best effort
          debugPrint('compressImage: reached min dimension (${curr.width}x${curr.height}), size=${out.lengthInBytes}');
          break;
        }
        curr = img.copyResize(curr, width: newW, height: newH, interpolation: img.Interpolation.average);
        quality = qualityStart - qualityStep; // restart near high quality, one step down
        out = encodedAtQuality(curr, quality);
        while (out.lengthInBytes > maxBytes && quality > minQuality) {
          quality -= qualityStep;
          out = encodedAtQuality(curr, quality);
        }
      }

      debugPrint('compressImage: final ${curr.width}x${curr.height}, q~$quality, bytes=${out.lengthInBytes}');
      return out;
    } catch (e) {
      debugPrint('compressImage error: $e');
      return null;
    }
  }

  // Decode a data:image/...;base64,... URL into bytes and mime type
  _DecodedDataUrl? _decodeDataUrl(String dataUrl) {
    try {
      // Expected pattern: data:<mime>;base64,<payload>
      final prefixEnd = dataUrl.indexOf(',');
      if (!dataUrl.startsWith('data:') || prefixEnd == -1) return null;
      final header = dataUrl.substring(5, prefixEnd); // e.g., image/jpeg;base64
      final mime = header.split(';').firstWhere((s) => s.contains('/'), orElse: () => 'image/jpeg');
      final b64 = dataUrl.substring(prefixEnd + 1);
      final bytes = base64Decode(b64);
      return _DecodedDataUrl(bytes: bytes, mime: mime);
    } catch (e) {
      debugPrint('decode dataUrl failed: $e');
      return null;
    }
  }

  Future<void> _retryUpload() async {
    if (_imageBytes == null) return;
    try {
      final myToken = ++_imagePickToken;
      final bytes = _imageBytes!;
      final storage = StorageService(FirebaseStorage.instance);
      final handle = storage.startUploadPartImage(bytes, mimeType: 'image/jpeg', timeout: const Duration(seconds: 60));
      final future = handle.future;
      setState(() {
        if (myToken == _imagePickToken) {
          _uploadingImage = true;
          _imageUploadFuture = future;
          _uploadHandle = handle;
        }
      });
      final url = await future;
      if (!mounted) return;
      setState(() {
        if (myToken == _imagePickToken) {
          _imageDataUrl = url;
          _imageBytes = null;
          _uploadingImage = false;
          _uploadHandle = null;
          debugPrint('AddPartPage: retry upload success (token=$myToken) urlLen=${url.length}');
        }
      });
    } catch (e) {
      debugPrint('AddPartPage: retry upload failed: $e');
      final fallbackApplied = await _tryFallbackToInline(_imageBytes, mime: 'image/jpeg');
      if (!fallbackApplied) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao enviar. Tente novamente.')));
        setState(() {
          _uploadingImage = false;
          _uploadHandle = null;
          _imageUploadFuture = null;
        });
      }
    }
  }

  Future<bool> _tryFallbackToInline(Uint8List? bytes, {String? mime}) async {
    try {
      if (bytes == null) return false;
      final int len = bytes.lengthInBytes;
      const int maxInlineBytes = 600 * 1024;
      if (len > maxInlineBytes) {
        debugPrint('Inline fallback skipped: image too large ($len bytes)');
        return false;
      }
      final b64 = base64Encode(bytes);
      final type = (mime != null && mime.isNotEmpty) ? mime : 'image/jpeg';
      final dataUrl = 'data:$type;base64,$b64';
      if (!mounted) return false;
      setState(() {
        _imageDataUrl = dataUrl;
        _imageBytes = null;
        _uploadingImage = false;
        _uploadHandle = null;
        _imageUploadFuture = null;
      });
      debugPrint('Inline fallback applied: dataUrlLen=${dataUrl.length} bytes=$len');
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Usando imagem incorporada (sem upload).')));
      return true;
    } catch (e) {
      debugPrint('Inline fallback failed: $e');
      return false;
    }
  }

  void _cancelUpload() {
    try {
      debugPrint('AddPartPage: user requested cancel upload');
      _uploadHandle?.cancel();
    } catch (e) {
      debugPrint('AddPartPage: cancel upload failed: $e');
    } finally {
      if (mounted) {
        setState(() {
          _uploadingImage = false;
          _imageUploadFuture = null;
          _uploadHandle = null;
        });
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Envio cancelado.')));
      }
    }
  }

  String? _mapCategoryToKey(String? label) {
    if (label == null) return null;
    final l = label.trim().toLowerCase();
    switch (l) {
      case 'bombas':
      case 'bomba':
        return 'bombas';
      case 'dosadoras':
      case 'dosadora':
        return 'dosadoras';
      case 'modulos':
      case 'módulos':
      case 'modulo':
      case 'módulo':
        return 'modulos';
      case 'chicotes':
      case 'chicote':
        return 'chicotes';
      case 'unidades':
      case 'unidade':
        return 'unidades';
      case 'sensores':
      case 'sensor':
        return 'sensores';
      case 'paineis':
      case 'painéis':
      case 'painel':
        return 'paineis';
      // Legacy / sinônimos comuns
      case 'motor':
      case 'motores':
        // Mapear "motor" para a categoria mais próxima disponível
        return 'unidades';
      default:
        return null;
    }
  }

  String _mapKeyToCategory(String key) {
    switch (key) {
      case 'bombas':
        return 'Bombas';
      case 'dosadoras':
        return 'Dosadoras';
      case 'modulos':
        return 'Modulos';
      case 'chicotes':
        return 'Chicotes';
      case 'unidades':
        return 'Unidades';
      case 'sensores':
        return 'Sensores';
      case 'paineis':
        return 'Paineis';
      default:
        return 'Outros';
    }
  }

  @override
  Widget build(BuildContext context) {
    final initial = widget.initial ?? _resolvedInitial;
    final isEditing = initial != null; // only treat as edit when data is loaded
    final openedForEditById = widget.initial == null && (widget.partId != null && widget.partId!.isNotEmpty);
    final isAdmin = context.watch<AppState>().currentUser.isAdmin;
    final bool canUseManualAuctionEnd = isAdmin || kDebugMode || AppConfig.enableManualAuctionEndForTests || _manualAuctionEndUnlockedLocal;
    // Helpful trace for QA (safe in release; just prints to console).
    debugPrint('AddPartPage: build isAdmin=$isAdmin isAuction=$_isAuction canUseManualAuctionEnd=$canUseManualAuctionEnd unlockedLocal=$_manualAuctionEndUnlockedLocal');
    Widget body = openedForEditById && initial == null
          ? _loadingPart
              ? const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator()))
              : Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(mainAxisSize: MainAxisSize.min, children: [
                      const Icon(Icons.report_gmailerrorred_outlined, size: 48),
                      const SizedBox(height: 12),
                      Text(_loadError ?? 'Anúncio não encontrado.', style: Theme.of(context).textTheme.titleMedium, textAlign: TextAlign.center),
                      const SizedBox(height: 12),
                      FilledButton.icon(onPressed: () => context.pop(), icon: const Icon(Icons.arrow_back), label: const Text('Voltar')),
                    ]),
                  ),
                )
          : SingleChildScrollView(
        padding: const EdgeInsets.all(16.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Image picker / preview
              InkWell(
                borderRadius: BorderRadius.circular(AppRadius.md),
                onTap: () {
                  if (_uploadingImage) {
                    _cancelUpload();
                    return;
                  }
                  _onPickImage();
                },
                child: Container(
                  height: 200,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.surfaceContainerHighest,
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    border: Border.all(color: Theme.of(context).colorScheme.outline, style: BorderStyle.solid),
                  ),
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(AppRadius.md),
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_imageBytes != null)
                          Image.memory(_imageBytes!, fit: BoxFit.contain)
                        else if (_imageDataUrl != null && _imageDataUrl!.isNotEmpty)
                          AppImage(imageUrl: _imageDataUrl!, fit: BoxFit.contain)
                        else ...[
                          // Use existing image when editing
                          if (isEditing)
                            Builder(builder: (context) {
                              final part = initial; // non-null inside isEditing branch
                              final existingUrl = part.imageUrl;
                              return existingUrl.isNotEmpty
                                  ? AppImage(imageUrl: existingUrl, fit: BoxFit.contain)
                                  : const AddPartImagePlaceholder();
                            })
                          else
                            const AddPartImagePlaceholder(),
                        ],
                        Align(
                          alignment: Alignment.bottomRight,
                          child: GestureDetector(
                            behavior: HitTestBehavior.opaque,
                            onTap: () {
                              if (_uploadingImage) return; // ignore taps while uploading
                              // If we have a memory preview and no URL → allow retry
                              if (_imageBytes != null && (_imageDataUrl == null || _imageDataUrl!.isEmpty)) {
                                _retryUpload();
                                return;
                              }
                              // Default: open picker
                              _onPickImage();
                            },
                            child: Container(
                              margin: const EdgeInsets.all(8),
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                              decoration: BoxDecoration(
                                color: Theme.of(context).colorScheme.surface.withValues(alpha: 0.85),
                                borderRadius: BorderRadius.circular(20),
                                border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  if (_uploadingImage) ...[
                                    SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.primary)),
                                    const SizedBox(width: 6),
                                    Text('Enviando foto…', style: Theme.of(context).textTheme.labelSmall),
                                    const SizedBox(width: 8),
                                    Icon(Icons.close, size: 16, color: Theme.of(context).colorScheme.error),
                                    const SizedBox(width: 4),
                                    Text('Cancelar', style: Theme.of(context).textTheme.labelSmall?.copyWith(color: Theme.of(context).colorScheme.error)),
                                  ] else if (_imageBytes != null && (_imageDataUrl == null || _imageDataUrl!.isEmpty)) ...[
                                    Icon(Icons.refresh_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                                    const SizedBox(width: 6),
                                    Text('Reenviar foto', style: Theme.of(context).textTheme.labelSmall),
                                  ] else ...[
                                    Icon(Icons.add_a_photo_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
                                    const SizedBox(width: 6),
                                    Text('Adicionar foto', style: Theme.of(context).textTheme.labelSmall),
                                  ]
                                ],
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 24),
              Text(
                'Dica: se o envio falhar, toque em "Reenviar foto" ou escolha uma imagem menor (<600KB).',
                style: Theme.of(context).textTheme.labelSmall,
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _titleCtrl,
                decoration: const InputDecoration(
                  labelText: 'Título do Anúncio',
                  hintText: 'Ex: Motor Scania 113',
                ),
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe o título' : null,
              ),
              const SizedBox(height: 16),
              
              Row(
                children: [
                  Expanded(
                    child: TextFormField(
                      controller: _priceCtrl,
                      decoration: const InputDecoration(
                        labelText: 'Preço (R\$)',
                        prefixText: 'R\$ ',
                      ),
                      keyboardType: TextInputType.number,
                      validator: (v) {
                        if (v == null || v.trim().isEmpty) return 'Informe o preço';
                        final raw = v.replaceAll('.', '').replaceAll(',', '.');
                        final val = double.tryParse(raw);
                        if (val == null || val <= 0) return 'Preço inválido';
                        return null;
                      },
                    ),
                  ),
                  const SizedBox(width: 16),
                  Expanded(
                    child: Builder(
                      builder: (context) {
                        // Compute a safe dropdown value every build, mapping legacy/sinônimos
                        const allowed = ['bombas','dosadoras','modulos','chicotes','unidades','sensores','paineis'];
                        final rawKey = _category; // internal key when possible, may contain legacy
                        final mappedKey = _mapCategoryToKey(rawKey) ?? rawKey; // e.g., 'motor' -> 'unidades'
                        final String? dropdownValue = allowed.contains(mappedKey) ? mappedKey : null;

                        // Previous label from loaded data for helper text (if any)
                        final previousLabelRaw = (widget.initial ?? _resolvedInitial)?.category.trim();
                        final bool showHelper = dropdownValue == null && (previousLabelRaw != null && previousLabelRaw.isNotEmpty);
                        final previousLabel = previousLabelRaw ?? '';

                        debugPrint('AddPartPage: build dropdown value rawKey="$rawKey" mapped="$mappedKey" final="$dropdownValue" prevLabel="$previousLabel"');
                        return DropdownButtonFormField<String>(
                          key: ValueKey('dd_category_${dropdownValue ?? 'null'}'), // reset internal state if value changes
                          value: dropdownValue,
                          decoration: InputDecoration(
                            labelText: 'Categoria',
                            hintText: 'Selecione',
                            helperText: showHelper ? 'Categoria anterior: $previousLabel. Selecione uma opção válida.' : null,
                          ),
                          items: const [
                            DropdownMenuItem(value: 'bombas', child: Text('Bombas')),
                            DropdownMenuItem(value: 'dosadoras', child: Text('Dosadoras')),
                            DropdownMenuItem(value: 'modulos', child: Text('Modulos')),
                            DropdownMenuItem(value: 'chicotes', child: Text('Chicotes')),
                            DropdownMenuItem(value: 'unidades', child: Text('Unidades')),
                            DropdownMenuItem(value: 'sensores', child: Text('Sensores')),
                            DropdownMenuItem(value: 'paineis', child: Text('Paineis')),
                          ],
                          onChanged: (v) {
                            setState(() => _category = v ?? 'bombas');
                            debugPrint('AddPartPage: category changed to "$_category"');
                          },
                          validator: (v) => (v == null || !allowed.contains(v)) ? 'Selecione uma categoria' : null,
                        );
                      },
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              TextFormField(
                controller: _descCtrl,
                decoration: InputDecoration(
                  labelText: 'Descrição Detalhada',
                  hintText: 'Descreva o estado da peça, ano, compatibilidade...',
                  alignLabelWithHint: true,
                  suffixIcon: _generatingDesc
                      ? Padding(
                          padding: const EdgeInsets.all(12),
                          child: SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Theme.of(context).colorScheme.primary)),
                        )
                      : IconButton(
                          tooltip: 'Gerar com IA',
                          icon: Icon(Icons.auto_awesome, color: Theme.of(context).colorScheme.primary),
                          onPressed: _onGenerateDescription,
                        ),
                ),
                maxLines: 6,
                validator: (v) => (v == null || v.trim().isEmpty) ? 'Informe a descrição' : null,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<ItemCondition>(
                value: _condition,
                decoration: const InputDecoration(labelText: 'Condição'),
                items: const [
                  DropdownMenuItem(value: ItemCondition.newPart, child: Text('Novo')),
                  DropdownMenuItem(value: ItemCondition.used, child: Text('Usado')),
                  DropdownMenuItem(value: ItemCondition.refurbished, child: Text('Recondicionado')),
                ],
                onChanged: (v) => setState(() => _condition = v ?? ItemCondition.used),
              ),
              const SizedBox(height: 24),

              // Admin-only: estoque
              if (isAdmin && !_isAuction) ...[
                TextFormField(
                  controller: _stockCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Quantidade em estoque',
                    hintText: 'Deixe vazio para ilimitado',
                  ),
                  keyboardType: TextInputType.number,
                  validator: (v) {
                    if (!isAdmin || _isAuction) return null;
                    final s = v?.trim() ?? '';
                    if (s.isEmpty) return null; // ilimitado
                    final n = int.tryParse(s);
                    if (n == null || n < 0) return 'Informe um número inteiro ≥ 0';
                    return null;
                  },
                ),
                const SizedBox(height: 24),
              ],

              if (!isEditing)
                SwitchListTile(
                  title: const Text('Vender como Leilão?'),
                  subtitle: const Text('Habilitar lances por tempo limitado'),
                  value: _isAuction,
                  onChanged: (val) => setState(() {
                    _isAuction = val;
                    if (val) {
                      // Lance inicial fixo em 100
                      _startBidCtrl.text = '100';
                    }
                  }),
                  activeColor: Theme.of(context).colorScheme.primary,
                ),

                if (_isAuction) ...[
                  const SizedBox(height: 16),
                  // More explicit (hard-to-miss) QA section so you can always unlock on device.
                  Container(
                    padding: const EdgeInsets.all(12),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surfaceContainerHighest,
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: Theme.of(context).colorScheme.outlineVariant),
                    ),
                    child: Row(children: [
                      Icon(Icons.science_outlined, color: Theme.of(context).colorScheme.primary),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text('Testes (encerramento manual)', style: Theme.of(context).textTheme.titleSmall),
                          const SizedBox(height: 2),
                          Text(
                            canUseManualAuctionEnd
                                ? 'Liberado neste aparelho.'
                                : 'Bloqueado. Libere para escolher data/hora do encerramento.',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      OutlinedButton.icon(
                        onPressed: _promptToggleManualAuctionEndUnlock,
                        icon: Icon(canUseManualAuctionEnd ? Icons.lock_open_outlined : Icons.lock_outline),
                        label: Text(canUseManualAuctionEnd ? 'Desativar' : 'Liberar'),
                      ),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: TextFormField(
                        controller: _startBidCtrl,
                        decoration: const InputDecoration(
                          labelText: 'Lance Inicial',
                          prefixText: 'R\$ ',
                          helperText: 'Fixo em R\$\u00a0100,00',
                        ),
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        enabled: false,
                        readOnly: true,
                        validator: (_) => null,
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  Builder(builder: (ctx) {
                    DateTime _endAt21(DateTime base) {
                      final endToday = DateTime(base.year, base.month, base.day, 21, 0);
                      return base.isBefore(endToday) ? endToday : endToday.add(const Duration(days: 1));
                    }
                    final end = _endAt21(DateTime.now());
                    return InputDecorator(
                      decoration: InputDecoration(
                        labelText: 'Encerramento',
                        prefixIcon: const Icon(Icons.schedule),
                        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                        helperText: canUseManualAuctionEnd
                            ? 'Padrão: 21:00. Você pode usar encerramento manual para testes.'
                            : 'Encerramento sempre às 21:00. Dica: libere o modo teste acima.',
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        child: Row(children: [
                          Expanded(child: Text('Encerra em ${_fmtDateTime(end)}', style: Theme.of(context).textTheme.bodyMedium)),
                          // Keep the icon as an additional entry point (some users look here).
                          IconButton(
                            tooltip: canUseManualAuctionEnd ? 'Modo teste liberado' : 'Liberar modo teste',
                            onPressed: _promptToggleManualAuctionEndUnlock,
                            icon: Icon(
                              canUseManualAuctionEnd ? Icons.lock_open_outlined : Icons.lock_outline,
                              color: canUseManualAuctionEnd ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onSurfaceVariant,
                            ),
                          )
                        ]),
                      ),
                    );
                  }),
                  const SizedBox(height: 10),
                  Opacity(
                    opacity: canUseManualAuctionEnd ? 1 : 0.55,
                    child: SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Encerramento manual (teste)'),
                      subtitle: Text(
                        canUseManualAuctionEnd
                            ? 'Defina uma data/hora diferente do padrão das 21:00'
                            : 'Bloqueado. Toque no cadeado acima para liberar neste aparelho.',
                      ),
                      value: _overrideAuctionEndTime,
                      onChanged: !canUseManualAuctionEnd
                          ? null
                          : (v) => setState(() {
                              _overrideAuctionEndTime = v;
                              if (!v) _manualAuctionEndTime = null;
                            }),
                      activeColor: Theme.of(context).colorScheme.primary,
                    ),
                  ),
                  AnimatedSwitcher(
                    duration: const Duration(milliseconds: 220),
                    child: (!_overrideAuctionEndTime || !canUseManualAuctionEnd)
                        ? const SizedBox.shrink()
                        : InputDecorator(
                            decoration: InputDecoration(
                              labelText: 'Encerramento (manual)',
                              prefixIcon: const Icon(Icons.edit_calendar_outlined),
                              border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                            ),
                            child: Row(children: [
                              Expanded(
                                child: Text(
                                  (_manualAuctionEndTime == null) ? 'Selecione…' : _fmtDateTime(_manualAuctionEndTime!),
                                  style: Theme.of(context).textTheme.bodyMedium,
                                ),
                              ),
                              TextButton.icon(
                                onPressed: () => _pickAuctionEndTime(context),
                                icon: const Icon(Icons.calendar_month),
                                label: const Text('Alterar'),
                              ),
                            ]),
                          ),
                  ),
                ],

              const SizedBox(height: 32),
              ElevatedButton(
                onPressed: (_saving || _uploadingImage || (_imageBytes != null && (_imageDataUrl == null || _imageDataUrl!.isEmpty)))
                    ? null
                    : () => _onSubmit(context, isEditing),
                child: _saving
                    ? const SizedBox(height: 20, width: 20, child: CircularProgressIndicator(strokeWidth: 2))
                    : Text(isEditing ? 'Salvar alterações' : (_isAuction ? 'Publicar Leilão' : 'Publicar Anúncio')),
              ),
            ],
          ),
        ),
      );

    if (widget.embedded) return body;
    return Scaffold(
      appBar: BackAppBar(title: Text(isEditing ? 'Editar Peça' : (_isAuction ? 'Criar Leilão' : 'Vender Peça'))),
      body: body,
    );
  }
}

class AddPartImagePlaceholder extends StatelessWidget {
  const AddPartImagePlaceholder({super.key});

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(Icons.camera_alt_outlined, size: 48, color: Theme.of(context).colorScheme.primary),
          const SizedBox(height: 8),
          Text('Adicionar Fotos', style: Theme.of(context).textTheme.labelLarge),
        ],
      ),
    );
  }
}

class _DecodedDataUrl {
  final Uint8List bytes;
  final String mime;
  _DecodedDataUrl({required this.bytes, required this.mime});
}
