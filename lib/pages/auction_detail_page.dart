import 'dart:async';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
// removed duplicate import of time_utils.dart (already imported above)
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/models/auction.dart';
import 'package:truckfastapp/theme.dart';
import 'package:provider/provider.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:truckfastapp/state/app_state.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:truckfastapp/config/branding.dart';
import 'package:truckfastapp/utils/time_utils.dart';
import 'package:truckfastapp/services/order_repository.dart';
import 'package:truckfastapp/services/notifications_service.dart';
import 'package:firebase_auth/firebase_auth.dart' as fb_auth;

class AuctionDetailPage extends StatefulWidget {
  final String auctionId;
  const AuctionDetailPage({super.key, required this.auctionId});

  @override
  State<AuctionDetailPage> createState() => _AuctionDetailPageState();
}

class _AuctionDetailPageState extends State<AuctionDetailPage> {
  Auction? auction;
  late Timer _timer;
  late Duration _timeLeft;
  late TextEditingController _bidController;
  bool _precachedImage = false;
  String? _precachedForId;
  StreamSubscription<Auction?>? _auctionSub;
  // Admin-only: current leader (last bidder) display
  String? _leaderDisplay;
  String? _leaderIdLoaded;
  bool _loadingLeader = false;

  // Win flow
  bool _didHandleWin = false;
  bool _didAutoNavigateToPix = false;
  late final OrderRepository _orders;

  /// Retorna o próximo múltiplo de 100 estritamente maior que o lance atual
  double get _nextSuggestedHundred {
    final current = auction?.currentBid ?? 0;
    final hundreds = (current / 100).floor();
    final isExactHundred = (current / 100).remainder(1).abs() < 1e-6;
    final nextHundreds = isExactHundred ? hundreds + 1 : (current / 100).ceil();
    return nextHundreds * 100.0;
  }

  @override
  void initState() {
    super.initState();
    _orders = OrderRepository(FirebaseFirestore.instance);
    // Time updater
    _timeLeft = Duration.zero;
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return;
      final a = auction;
      if (a != null) setState(() => _timeLeft = a.timeLeft);
    });
    _bidController = TextEditingController();
    // Start real-time listener for this auction
    // Delay subscription to when context is available
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final state = context.read<AppState>();
      _auctionSub = state.streamAuctionById(widget.auctionId).listen((a) {
        if (!mounted) return;
        if (a != null) {
          setState(() {
            auction = a;
            _timeLeft = a.timeLeft;
          });
          _maybeReloadLeader();
          _maybeHandleAuctionWon(a);
        }
      }, onError: (e) => debugPrint('auction stream error: $e'));
    });
  }

  @override
  void dispose() {
    _timer.cancel();
    _bidController.dispose();
    _auctionSub?.cancel();
    super.dispose();
  }

  String _formatTimeLeft(Duration d) {
    if (d.inSeconds <= 0) return 'Encerrado';
    final hours = d.inHours;
    final minutes = d.inMinutes.remainder(60);
    final seconds = d.inSeconds.remainder(60);
    return '${hours}h ${minutes}m ${seconds}s';
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    auction ??= state.auctions.firstWhere(
      (a) => a.id == widget.auctionId,
      orElse: () => Auction(
        id: '',
        title: '',
        description: '',
        currentBid: 100, // nunca mostrar 0 como fallback
        endTime: DateTime.now(),
        imageUrl: '',
        sellerName: '',
        bidCount: 0,
      ),
    );
    if (auction == null || auction!.id.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('Leilão')),
        body: Center(child: Text('Leilão não encontrado', style: Theme.of(context).textTheme.titleMedium)),
      );
    }

    final auct = this.auction!;
    final currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
    final isEnded = _timeLeft.inSeconds <= 0;
    final isEndingSoon = _timeLeft.inHours < 1 && !isEnded;

    final uid = fb_auth.FirebaseAuth.instance.currentUser?.uid;
    final isLoggedIn = uid != null && uid.isNotEmpty && !(fb_auth.FirebaseAuth.instance.currentUser?.isAnonymous ?? true);
    final isWinner = isLoggedIn && (auct.lastBidderId ?? '').trim().isNotEmpty && (auct.lastBidderId == uid);

    // If admin mode becomes enabled on this page, resolve leader info
    if (state.adminMode && (auct.lastBidderId?.isNotEmpty ?? false) && auct.lastBidderId != _leaderIdLoaded) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeReloadLeader());
    }

    // Precache hero image once
    if (!_precachedImage || _precachedForId != auct.id) {
      _precachedForId = auct.id;
      _precacheImage(auct.imageUrl);
    }

    return Scaffold(
      body: CustomScrollView(
        slivers: [
          SliverAppBar(
            pinned: true,
            expandedHeight: 280,
            leading: IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () {
                debugPrint('[AuctionDetail] Back arrow tapped -> pop()');
                try {
                  context.pop();
                } catch (e) {
                  debugPrint('[AuctionDetail] pop error: $e');
                }
              },
            ),
            actions: [
              if (state.adminMode)
                PopupMenuButton<String>(
                  onSelected: (value) {
                    if (value == 'edit') {
                      _showEditSheet(context, state);
                    } else if (value == 'delete') {
                      _confirmDelete(context, state);
                    }
                  },
                  itemBuilder: (context) => const [
                    PopupMenuItem(value: 'edit', child: Text('Editar')),
                    PopupMenuItem(value: 'delete', child: Text('Excluir')),
                  ],
                ),
            ],
            flexibleSpace: FlexibleSpaceBar(
              background: Stack(
                fit: StackFit.expand,
                children: [
                  Hero(tag: 'auction-${auct.id}', child: AppImage(imageUrl: auct.imageUrl, fit: BoxFit.cover)),
                  Positioned(
                    top: 16, left: 16,
                      child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                      decoration: BoxDecoration(
                          color: isEnded ? Theme.of(context).colorScheme.outline : Theme.of(context).colorScheme.secondary,
                        borderRadius: BorderRadius.circular(AppRadius.sm),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                            Icon(isEnded ? Icons.hourglass_disabled : Icons.schedule, color: isEnded ? Theme.of(context).colorScheme.onSurface : Theme.of(context).colorScheme.onSecondary, size: 14),
                          const SizedBox(width: 6),
                          Text(
                            isEnded ? 'ENCERRADO' : TimeUtils.endBadgeText(auct.endTime),
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: isEnded ? Theme.of(context).colorScheme.onSurface : Theme.of(context).colorScheme.onSecondary,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  Positioned(
                    right: 16, bottom: 16,
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.inverseSurface.withValues(alpha: 0.7),
                        borderRadius: BorderRadius.circular(AppRadius.full),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.timer_outlined, color: isEndingSoon ? Theme.of(context).colorScheme.primary : Theme.of(context).colorScheme.onInverseSurface, size: 16),
                          const SizedBox(width: 6),
                          Text(
                            _formatTimeLeft(_timeLeft),
                            style: Theme.of(context).textTheme.labelSmall?.copyWith(
                              color: Theme.of(context).colorScheme.onInverseSurface,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  )
                ],
              ),
            ),
          ),
          SliverToBoxAdapter(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(auct.title, style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 6),
                  Row(children: [
                    Icon(Icons.storefront_outlined, color: Theme.of(context).colorScheme.secondary, size: 18),
                    const SizedBox(width: 6),
                    Expanded(child: Text(Branding.marketplaceSellerDisplay, style: Theme.of(context).textTheme.bodyMedium)),
                  ]),
                  const SizedBox(height: 12),
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: Theme.of(context).colorScheme.surface,
                      borderRadius: BorderRadius.circular(AppRadius.lg),
                      border: Border.all(color: Theme.of(context).dividerColor.withValues(alpha: 0.2)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Lance atual', style: Theme.of(context).textTheme.bodyMedium),
                            Text(currency.format(auct.currentBid), style: Theme.of(context).textTheme.titleLarge?.copyWith(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.w800)),
                          ],
                        ),
                        if (state.adminMode && (auct.lastBidderId?.isNotEmpty ?? false)) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            crossAxisAlignment: CrossAxisAlignment.center,
                            children: [
                              Row(children: [
                                Icon(Icons.admin_panel_settings_outlined, size: 16, color: Theme.of(context).colorScheme.secondary),
                                const SizedBox(width: 6),
                                Text('Líder (admin):', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.secondary)),
                              ]),
                              const SizedBox(width: 8),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.centerRight,
                                  child: Text(
                                    _leaderDisplay ?? (_loadingLeader ? 'Carregando…' : '#${auct.lastBidderId!.substring(0, auct.lastBidderId!.length >= 6 ? 6 : auct.lastBidderId!.length)}…'),
                                    style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
                                    overflow: TextOverflow.ellipsis,
                                    softWrap: false,
                                    textAlign: TextAlign.right,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if ((auct.marketPrice ?? 0) > 0) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Row(children: [
                                Icon(Icons.storefront_outlined, size: 16, color: Theme.of(context).colorScheme.secondary),
                                const SizedBox(width: 6),
                                Text('Preço no Marketplace', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.secondary)),
                              ]),
                              Text(
                                currency.format(auct.marketPrice),
                                style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.secondary, fontWeight: FontWeight.w600),
                              ),
                            ],
                          ),
                        ],
                        const SizedBox(height: 8),
                        Text('Próximo múltiplo sugerido: ${currency.format(_nextSuggestedHundred)}', style: Theme.of(context).textTheme.bodySmall),
                        const SizedBox(height: 4),
                        Text('Lances devem ser múltiplos de R\$ 100,00', style: Theme.of(context).textTheme.bodySmall?.copyWith(color: Theme.of(context).colorScheme.secondary)),
                        const SizedBox(height: 16),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: _bidController,
                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                inputFormatters: [
                                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.,\s]')),
                                ],
                                decoration: const InputDecoration(
                                  labelText: 'Seu lance',
                                  prefixIcon: Icon(Icons.attach_money),
                                ),
                              ),
                            ),
                            const SizedBox(width: 12),
                            IconButton(
                              onPressed: isEnded
                                  ? null
                                  : () {
                                      try {
                                        final a = auction; if (a == null) return;
                                        const step = 100.0;
                                        final brNumber = NumberFormat.decimalPattern('pt_BR');
                                        final currentInput = _parseLocalizedMoney(_bidController.text) ?? 0;

                                        double nextValue;
                                        if (currentInput <= a.currentBid) {
                                          // Começa no próximo múltiplo de 100 acima do lance atual
                                          nextValue = _nextSuggestedHundred;
                                        } else {
                                          // Se já é múltiplo de 100, apenas soma 100; senão, arredonda para cima ao próximo múltiplo
                                          final isExactHundred = (currentInput / 100).remainder(1).abs() < 1e-6;
                                          nextValue = isExactHundred
                                              ? currentInput + step
                                              : (currentInput / 100).ceil() * 100.0;
                                          // Garante que sempre fique acima do lance atual
                                          if (nextValue <= a.currentBid) {
                                            nextValue = _nextSuggestedHundred;
                                          }
                                        }

                                        _bidController.text = brNumber.format(nextValue);
                                      } catch (e) {
                                        debugPrint('increment bid failed: $e');
                                      }
                                    },
                              icon: Icon(Icons.add, color: Theme.of(context).colorScheme.primary),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text('Descrição', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
                  const SizedBox(height: 8),
                  Text(auct.description, style: Theme.of(context).textTheme.bodyMedium),
                  const SizedBox(height: 24),
                ],
              ),
            ),
          ),
          const SliverToBoxAdapter(child: SizedBox(height: 80)),
        ],
      ),
      // Faz o CTA acompanhar a altura do teclado (especialmente no iOS),
      // evitando que o teclado numérico sobreponha o botão.
      bottomNavigationBar: AnimatedPadding(
        duration: const Duration(milliseconds: 180),
        curve: Curves.easeOut,
        padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
        child: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: AnimatedSwitcher(
            duration: const Duration(milliseconds: 220),
            switchInCurve: Curves.easeOut,
            switchOutCurve: Curves.easeIn,
            child: isEnded
                ? Row(
                    key: const ValueKey('ended_cta'),
                    children: [
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: isWinner
                              ? () => _goToPix(auct)
                              : (isLoggedIn ? null : () => context.go('/login')),
                          icon: Icon(isWinner ? Icons.qr_code_2 : Icons.hourglass_disabled, color: Theme.of(context).colorScheme.onPrimary),
                          label: Text(
                            isWinner
                                ? 'Pagar com Pix'
                                : (isLoggedIn ? 'Leilão encerrado' : 'Entrar para ver resultado'),
                          ),
                        ),
                      ),
                    ],
                  )
                : Row(
                    key: const ValueKey('bid_cta'),
                    children: [
                      Expanded(
                        child: ElevatedButton.icon(
                          onPressed: () => _placeBid(),
                          icon: Icon(Icons.gavel, color: Theme.of(context).colorScheme.onPrimary),
                          label: const Text('Dar lance'),
                        ),
                      ),
                    ],
                  ),
          ),
        ),
      ),
    );
  }

  Future<void> _maybeHandleAuctionWon(Auction a) async {
    try {
      if (_didHandleWin) return;

      // Only when ended and we have a clear winner.
      if (!a.isEnded) return;
      final winnerId = (a.lastBidderId ?? '').trim();
      if (winnerId.isEmpty) return;

      final user = fb_auth.FirebaseAuth.instance.currentUser;
      if (user == null || user.isAnonymous) return;
      if (user.uid != winnerId) return;

      // Ensure a placeholder order exists so the purchase shows up as
      // "Aguardando pagamento" immediately after the auction ends.
      // If the user already has an order, this is a safe no-op.
      final createdOrderId = await _orders.createAuctionPendingOrderIfMissing(
        auctionId: a.id,
        orderTitle: 'Leilão • ${a.title}',
        total: a.currentBid,
        imageUrl: a.imageUrl,
        partId: (a.partId ?? '').trim().isEmpty ? null : a.partId,
      );

      _didHandleWin = true;

      // 1) Bell feed notification (idempotent via deterministic doc id)
      try {
        final docId = 'auction_win_${a.id}_${winnerId}';
        final ref = FirebaseFirestore.instance.collection(FirestorePaths.notifications).doc(docId);
        await FirebaseFirestore.instance.runTransaction((tx) async {
          final snap = await tx.get(ref);
          if (snap.exists) return;
          tx.set(ref, {
            'type': 'auction',
            'kind': 'auction_won',
            'audience': 'user',
            'userId': winnerId,
            'title': 'Você venceu o leilão! 🏁',
            'body': 'Parabéns! Você venceu "${a.title}". Toque para pagar via Pix.',
            'auctionId': a.id,
            'payTitle': 'Leilão: ${a.title}',
            'total': a.currentBid,
            if (a.imageUrl.isNotEmpty) 'imageUrl': a.imageUrl,
            'createdAt': FieldValue.serverTimestamp(),
          });
        });
      } catch (e) {
        debugPrint('Auction win: failed to write bell notification for auction=${a.id}: $e');
      }

      // 2) OS local notification (mobile)
      try {
        final q = Uri(queryParameters: {
          'auctionId': a.id,
          'title': 'Leilão: ${a.title}',
          'total': a.currentBid.toStringAsFixed(2),
          'quantity': '1',
          if (a.imageUrl.isNotEmpty) 'imageUrl': a.imageUrl,
          if ((a.partId ?? '').isNotEmpty) 'partId': a.partId,
          if ((createdOrderId ?? '').isNotEmpty) 'orderId': createdOrderId,
        }).query;
        await NotificationsService.instance.showLocalNotificationNow(
          title: 'Você venceu o leilão!',
          body: 'Finalize o pagamento via Pix para "${a.title}".',
          route: '/pix-pay?$q',
        );
      } catch (e) {
        debugPrint('Auction win: local notification failed: $e');
      }

      // 3) Auto-navigate once (only if user is currently on this page)
      if (!mounted) return;
      if (_didAutoNavigateToPix) return;
      _didAutoNavigateToPix = true;
      // Give UI a tiny breath to avoid routing during rebuild.
      await Future<void>.delayed(const Duration(milliseconds: 120));
      if (!mounted) return;
      _goToPix(a, orderId: createdOrderId);
    } catch (e) {
      debugPrint('_maybeHandleAuctionWon failed: $e');
    }
  }

  void _goToPix(Auction a, {String? orderId}) {
    try {
      context.push('/pix-pay', extra: {
        'title': 'Leilão: ${a.title}',
        'total': a.currentBid,
        'quantity': 1,
        'imageUrl': a.imageUrl,
        'auctionId': a.id,
        if ((orderId ?? '').isNotEmpty) 'orderId': orderId,
        if ((a.partId ?? '').isNotEmpty) 'partId': a.partId,
      });
    } catch (e) {
      debugPrint('goToPix failed: $e');
    }
  }

  Future<void> _placeBid() async {
    try {
      final value = _parseLocalizedMoney(_bidController.text);
      if (value == null) {
        _showError('Informe um valor válido, ex: 1.500 ou 1.500,00');
        return;
      }
      // Validar múltiplo de 100
      final isMultipleOf100 = (value / 100).remainder(1).abs() < 1e-6;
      if (!isMultipleOf100) {
        _showError('O lance deve ser um múltiplo de R\$ 100,00');
        return;
      }
      final a = auction; if (a == null) return;
      // Regra: múltiplo de 100 e:
      // - no primeiro lance: pode ser igual ao valor inicial
      // - nos demais: precisa ser maior que o atual
      final bool isFirstBid = (a.bidCount <= 0) && ((a.lastBidderId ?? '').trim().isEmpty);
      final bool ok = isFirstBid ? (value >= a.currentBid) : (value > a.currentBid);
      if (!ok) {
        _showError(isFirstBid ? 'Seu lance precisa ser igual ou maior que o valor inicial.' : 'Seu lance precisa ser maior que o lance atual.');
        return;
      }
      await context.read<AppState>().placeBid(auctionId: a.id, value: value);
      _showSuccess('Lance enviado com sucesso!');
      _bidController.clear();
    } catch (e) {
      debugPrint('Falha ao enviar lance: $e');
      final msg = e.toString().toLowerCase();
      if (msg.contains('login-required')) {
        // Redireciona para login quando não autenticado
        if (mounted) context.go('/login');
        return;
      }
      if (msg.contains('permission-denied') || msg.contains('insufficient permissions')) {
        _showError('Sem permissão para dar lance. Tente entrar novamente ou aguarde atualização das regras.');
        return;
      }
      if (msg.contains('múltiplo') || msg.contains('multiplo')) {
        _showError('O lance deve ser um múltiplo de R\$ 100,00');
      } else if (msg.contains('inferior') || msg.contains('atual')) {
        _showError('Seu lance precisa ser maior que o atual.');
      } else {
        _showError('Valor inválido ou falha ao enviar o lance');
      }
    }
  }

  /// Converte uma entrada de dinheiro (pt-BR) em double.
  /// Aceita formatos como:
  /// - 1500
  /// - 1.500
  /// - 1.500,00
  /// - 1 500,00 (com espaço ou NBSP)
  double? _parseLocalizedMoney(String input) {
    try {
      if (input.trim().isEmpty) return null;
      // Remove moeda, espaços comuns e NBSP
      var s = input.replaceAll('\u00A0', '').replaceAll(' ', '').replaceAll('R\$', '');
      final hasComma = s.contains(',');
      final hasDot = s.contains('.');
      if (hasComma && hasDot) {
        final lastComma = s.lastIndexOf(',');
        final lastDot = s.lastIndexOf('.');
        if (lastComma > lastDot) {
          // vírgula como decimal, ponto como milhar
          s = s.replaceAll('.', '');
          s = s.replaceAll(',', '.');
        } else {
          // ponto como decimal, vírgula como milhar
          s = s.replaceAll(',', '');
        }
      } else if (hasComma) {
        // Só vírgula: tratar como decimal
        s = s.replaceAll('.', '');
        s = s.replaceAll(',', '.');
      } else if (hasDot) {
        // Só ponto presente: pode ser milhar (pt-BR) OU decimal (ex: 1500.00 vindo do código).
        // Heurística:
        // - Se a parte após o último ponto tem 2 dígitos, tratar como decimal.
        // - Se tem 3 dígitos, tratar como milhar (remover pontos).
        // - Caso contrário, remover pontos (mais seguro para entradas tipo 1.500.000).
        final lastDot = s.lastIndexOf('.');
        final decimals = lastDot >= 0 ? (s.length - lastDot - 1) : 0;
        if (decimals == 2) {
          // mantém como decimal
        } else {
          s = s.replaceAll('.', '');
        }
      } else {
        // Sem vírgula: remover vírgulas residuais
        s = s.replaceAll(',', '');
      }
      // Manter apenas dígitos e ponto decimal
      s = s.replaceAll(RegExp(r'[^0-9\.]'), '');
      if (s.isEmpty) return null;
      return double.tryParse(s);
    } catch (e) {
      debugPrint('parse money failed for "$input": $e');
      return null;
    }
  }

  void _showError(String message) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.error_outline, color: Theme.of(context).colorScheme.error, size: 40),
          const SizedBox(height: 8),
          Text(message, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
           SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => context.pop(), child: const Text('Entendi'))),
        ]),
      ),
    );
  }

  void _showSuccess(String message) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (context) => Padding(
        padding: const EdgeInsets.all(24),
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Icon(Icons.verified, color: Theme.of(context).colorScheme.primary, size: 40),
          const SizedBox(height: 8),
          Text(message, style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
          const SizedBox(height: 8),
           SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () => context.pop(), child: const Text('Fechar'))),
        ]),
      ),
    );
  }

  void _showEditSheet(BuildContext context, AppState state) {
    final a = auction!;
    final titleCtrl = TextEditingController(text: a.title);
    final descCtrl = TextEditingController(text: a.description);
    final bidCtrl = TextEditingController(text: a.currentBid.toStringAsFixed(2));
    DateTime selectedEnd = a.endTime;
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Theme.of(context).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (context) => Padding(
        padding: EdgeInsets.only(left: 16, right: 16, top: 16, bottom: MediaQuery.of(context).viewInsets.bottom + 16),
        child: StatefulBuilder(builder: (context, setM) {
          return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
            Center(
              child: Container(width: 40, height: 4, margin: const EdgeInsets.only(bottom: 16), decoration: BoxDecoration(color: Theme.of(context).dividerColor.withValues(alpha: 0.3), borderRadius: BorderRadius.circular(4))),
            ),
            Text('Editar leilão', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
            const SizedBox(height: 12),
            TextField(controller: titleCtrl, decoration: const InputDecoration(labelText: 'Título')),
            const SizedBox(height: 8),
            TextField(controller: descCtrl, maxLines: 3, decoration: const InputDecoration(labelText: 'Descrição')), 
            const SizedBox(height: 8),
            TextField(controller: bidCtrl, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Lance atual', prefixText: 'R\$ ')),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(child: Text('Encerra em: ${DateFormat('dd/MM/yyyy HH:mm', 'pt_BR').format(TimeUtils.toSaoPaulo(selectedEnd))}')),
              TextButton.icon(
                onPressed: () async {
                  final date = await showDatePicker(context: context, firstDate: DateTime.now(), lastDate: DateTime.now().add(const Duration(days: 365)), initialDate: selectedEnd);
                  if (date == null) return;
                  final time = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(selectedEnd));
                  if (time == null) return;
                  setM(() => selectedEnd = DateTime(date.year, date.month, date.day, time.hour, time.minute));
                },
                icon: const Icon(Icons.calendar_month),
                label: const Text('Alterar'),
              )
            ]),
            const SizedBox(height: 16),
            SizedBox(width: double.infinity, child: ElevatedButton(onPressed: () {
              try {
                final bid = double.parse(bidCtrl.text.replaceAll('.', '').replaceAll(',', '.'));
                final updated = Auction(
                  id: a.id,
                  title: titleCtrl.text.trim(),
                  description: descCtrl.text.trim(),
                  currentBid: bid,
                  endTime: selectedEnd,
                  imageUrl: a.imageUrl,
                  sellerName: a.sellerName,
                  bidCount: a.bidCount,
                  partId: a.partId,
                  marketPrice: a.marketPrice,
                );
                setState(() => this.auction = updated);
                state.updateAuction(updated);
                context.pop();
                _showSuccess('Leilão atualizado!');
              } catch (e) {
                debugPrint('Erro ao salvar edição: $e');
                _showError('Dados inválidos');
              }
            }, child: const Text('Salvar'))),
          ]);
        }),
      ),
    );
  }

  void _confirmDelete(BuildContext pageContext, AppState state) {
    bool isLoading = false;
    String? errorMsg;
    showModalBottomSheet(
      context: pageContext,
      backgroundColor: Theme.of(pageContext).colorScheme.surface,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(AppRadius.xl))),
      builder: (sheetContext) => StatefulBuilder(
        builder: (sheetContext, setM) {
          Future<void> _handleDelete() async {
            if (isLoading) return;
            setM(() => isLoading = true);
            final a = auction;
            if (a == null) {
              // Garanta que o botão não fique travado caso o item não esteja mais disponível
              setM(() {
                isLoading = false;
                errorMsg = 'Leilão não encontrado ou já removido.';
              });
              return;
            }
            debugPrint('UI: deleting auction id=${a.id} ...');
            try {
              await state.deleteAuction(a.id);
              if (!mounted) return;
              Navigator.of(sheetContext).pop();
              pageContext.pop();
              ScaffoldMessenger.of(pageContext).showSnackBar(const SnackBar(content: Text('Leilão excluído.')));
            } catch (e) {
              debugPrint('Falha ao excluir leilão ${a.id}: $e');
              // Mostra erro inline e libera o botão novamente
              final msg = e.toString();
              final isPermission = msg.toLowerCase().contains('permission-denied') || msg.toLowerCase().contains('insufficient permissions');
              setM(() {
                isLoading = false;
                errorMsg = isPermission
                    ? 'Sem permissão para excluir este leilão. Ative o Modo Admin ou ajuste as regras do Firebase.'
                    : 'Falha ao excluir. Tente novamente.';
              });
            } finally {
              // Deixe o finally idempotente: se já liberamos acima, manterá o estado consistente
              if (mounted) setM(() => isLoading = false);
            }
          }
          return Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.delete_outline, color: Theme.of(sheetContext).colorScheme.error, size: 40),
              const SizedBox(height: 8),
              Text('Excluir este leilão?', style: Theme.of(sheetContext).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.bold)),
              if (errorMsg != null) ...[
                const SizedBox(height: 8),
                Row(children: [
                  Icon(Icons.error_outline, size: 16, color: Theme.of(sheetContext).colorScheme.error),
                  const SizedBox(width: 6),
                  Expanded(child: Text(errorMsg!, style: Theme.of(sheetContext).textTheme.labelSmall?.copyWith(color: Theme.of(sheetContext).colorScheme.error)))
                ]),
              ],
              const SizedBox(height: 8),
              Row(children: [
                Expanded(child: OutlinedButton(onPressed: () => Navigator.of(sheetContext).pop(), child: const Text('Cancelar'))),
                const SizedBox(width: 12),
                Expanded(
                  child: ElevatedButton(
                    onPressed: isLoading ? null : _handleDelete,
                    child: isLoading
                        ? Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                            SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, valueColor: AlwaysStoppedAnimation<Color>(Theme.of(sheetContext).colorScheme.onPrimary))),
                            const SizedBox(width: 8),
                            const Text('Excluindo...'),
                          ])
                        : const Text('Excluir'),
                  ),
                ),
              ]),
            ]),
          );
        },
      ),
    );
  }

  void _precacheImage(String url) {
    try {
      if (url.isEmpty) return;
      if (url.startsWith('http://') || url.startsWith('https://')) {
        precacheImage(NetworkImage(url), context).then((_) => setState(() => _precachedImage = true));
      } else if (!url.startsWith('data:image')) {
        precacheImage(AssetImage(url), context).then((_) => setState(() => _precachedImage = true));
      }
    } catch (e) {
      debugPrint('precache image failed: $e');
    }
  }

  void _maybeReloadLeader() {
    try {
      final isAdmin = context.read<AppState>().adminMode;
      final uid = auction?.lastBidderId;
      if (!isAdmin) {
        if (_leaderDisplay != null || _leaderIdLoaded != null) {
          setState(() {
            _leaderDisplay = null;
            _leaderIdLoaded = null;
            _loadingLeader = false;
          });
        }
        return;
      }
      if (uid == null || uid.isEmpty) {
        if (_leaderDisplay != null || _leaderIdLoaded != null) {
          setState(() {
            _leaderDisplay = null;
            _leaderIdLoaded = null;
            _loadingLeader = false;
          });
        }
        return;
      }
      if (_leaderIdLoaded == uid && _leaderDisplay != null) return;
      _loadLeaderInfo(uid);
    } catch (e) {
      debugPrint('maybeReloadLeader error: $e');
    }
  }

  Future<void> _loadLeaderInfo(String uid) async {
    if (!mounted) return;
    setState(() {
      _loadingLeader = true;
      _leaderIdLoaded = uid;
    });
    try {
      final doc = await FirebaseFirestore.instance.collection(FirestorePaths.users).doc(uid).get();
      if (!mounted) return;
      if (!doc.exists) {
        setState(() {
          _leaderDisplay = '#${uid.substring(0, uid.length >= 6 ? 6 : uid.length)}…';
        });
        return;
      }
      final data = doc.data();
      final name = (data?['name'] as String?)?.trim();
      final email = (data?['email'] as String?)?.trim();
      String display;
      if (name != null && name.isNotEmpty && email != null && email.isNotEmpty) {
        display = '$name ($email)';
      } else if (name != null && name.isNotEmpty) {
        display = name;
      } else if (email != null && email.isNotEmpty) {
        display = email;
      } else {
        display = '#${uid.substring(0, uid.length >= 6 ? 6 : uid.length)}…';
      }
      setState(() => _leaderDisplay = display);
    } catch (e) {
      debugPrint('Failed to load leader info for $uid: $e');
      if (!mounted) return;
      setState(() {
        _leaderDisplay = '#${uid.substring(0, uid.length >= 6 ? 6 : uid.length)}…';
      });
    } finally {
      if (!mounted) return;
      setState(() => _loadingLeader = false);
    }
  }
}
