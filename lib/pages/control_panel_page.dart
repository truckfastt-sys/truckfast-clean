import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/components/app_image.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/skeleton_list.dart';
import 'package:truckfastapp/models/auction.dart';
import 'package:truckfastapp/services/firestore_paths.dart';
import 'package:truckfastapp/state/app_state.dart';

/// Painel de Controle: mostra em tempo real quem está liderando cada leilão e por qual valor.
class ControlPanelPage extends StatefulWidget {
  const ControlPanelPage({super.key, this.embedded = false});

  /// Quando true, renderiza apenas o corpo (sem Scaffold/AppBar) para uso em abas.
  final bool embedded;

  @override
  State<ControlPanelPage> createState() => _ControlPanelPageState();
}

class _ControlPanelPageState extends State<ControlPanelPage> {
  final _currency = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');
  Timer? _ticker;

  @override
  void initState() {
    super.initState();
    // Rebuild periodically so the panel clears automatically when an auction ends,
    // even if no Firestore snapshot arrives at that exact moment.
    _ticker = Timer.periodic(const Duration(seconds: 5), (_) {
      if (!mounted) return;
      setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();

    Widget buildBody() {
      if (state.auctionsLoading && state.auctions.isEmpty) {
        return const CustomScrollView(slivers: [SkeletonList(itemCount: 6, itemHeight: 88)]);
      }

      final now = DateTime.now();

      // Painel de Controle: mostrar apenas leilões em andamento (líderes atuais).
      // Após o encerramento, a lista zera automaticamente.
      final active = state.auctions.where((a) => a.endTime.isAfter(now)).toList(growable: false)
        ..sort((a, b) => a.endTime.compareTo(b.endTime));

      if (active.isEmpty) {
        return Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: EmptyState(
              icon: Icons.dashboard_customize_outlined,
              title: 'Nenhum leilão em andamento',
              message: 'Durante o período do leilão, o painel mostra quem está liderando. Ao encerrar, ele zera automaticamente.',
            ),
          ),
        );
      }

      final items = <Widget>[];

      items.add(Padding(
        padding: const EdgeInsets.fromLTRB(12, 14, 12, 8),
        child: Row(children: [
          Icon(Icons.bolt_outlined, size: 18, color: Theme.of(context).colorScheme.primary),
          const SizedBox(width: 8),
          Text('Em andamento', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
        ]),
      ));
      for (final a in active) {
        items.add(Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 10),
          child: _AuctionLeaderTile(auction: a, currency: _currency),
        ));
      }

      items.add(const SizedBox(height: 14));
      return ListView(padding: EdgeInsets.zero, children: items);
    }

    if (widget.embedded) return buildBody();

    return Scaffold(
      appBar: AppBar(title: const Text('Painel de Controle')),
      body: buildBody(),
    );
  }
}

class _AuctionLeaderTile extends StatelessWidget {
  const _AuctionLeaderTile({required this.auction, required this.currency});

  final Auction auction;
  final NumberFormat currency;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final timeLeft = auction.endTime.difference(DateTime.now());
    final remaining = timeLeft.isNegative ? 'Encerrado' : _formatDuration(timeLeft);

    return Card(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: [
          ClipRRect(
            borderRadius: BorderRadius.circular(10),
            child: SizedBox(
              height: 64,
              width: 64,
              child: AppImage(imageUrl: auction.imageUrl, fit: BoxFit.cover),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(auction.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: 4),
              Row(children: [
                Icon(Icons.timer_outlined, size: 16, color: cs.primary),
                const SizedBox(width: 6),
                Text(remaining, style: theme.textTheme.labelMedium),
              ]),
              const SizedBox(height: 8),
              Row(children: [
                Icon(Icons.gavel, size: 18, color: cs.primary),
                const SizedBox(width: 6),
                Text('Lance atual: ' + currency.format(auction.currentBid), style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600)),
              ]),
              const SizedBox(height: 6),
              Row(children: [
                Icon(Icons.emoji_events_outlined, size: 18, color: cs.secondary),
                const SizedBox(width: 6),
                Flexible(child: _LeaderNameInline(userId: auction.lastBidderId, displayName: auction.lastBidderName)),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  String _formatDuration(Duration d) {
    if (d.inMinutes <= 0) return 'menos de 1 min';
    if (d.inHours <= 0) return '${d.inMinutes} min restantes';
    final h = d.inHours;
    final m = d.inMinutes.remainder(60);
    return m > 0 ? '${h}h ${m}m restantes' : '${h}h restantes';
  }
}

/// Mostra o nome do usuário a partir do uid, ouvindo em tempo real o documento em /users/{uid}.
class _LeaderNameInline extends StatelessWidget {
  const _LeaderNameInline({required this.userId, required this.displayName});
  final String? userId;
  final String? displayName;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final provided = (displayName ?? '').trim();
    if (provided.isNotEmpty) {
      return Text('Líder: ' + provided, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600));
    }
    if (userId == null || userId!.isEmpty) {
      return Text('Sem líder no momento', style: theme.textTheme.bodyMedium);
    }
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection(FirestorePaths.users).doc(userId!).snapshots(),
      builder: (context, snap) {
        if (snap.connectionState == ConnectionState.waiting) {
          return Text('Buscando líder…', style: theme.textTheme.bodyMedium);
        }
        if (snap.hasError) {
          // Common when rules deny reading other users; keep UI usable.
          return Text('Usuário: ${_shortId(userId!)}…', style: theme.textTheme.bodyMedium);
        }
        if (!snap.hasData || !snap.data!.exists) {
          return Text('Usuário: ${_shortId(userId!)}…', style: theme.textTheme.bodyMedium);
        }
        final data = snap.data!.data() ?? <String, dynamic>{};
        final name = _resolveNameFromUserDoc(data);
        if (name.isEmpty) return Text('Usuário: ${_shortId(userId!)}…', style: theme.textTheme.bodyMedium);
        return Text('Líder: ' + name, style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600));
      },
    );
  }

  String _shortId(String uid) {
    final n = uid.length.clamp(0, 6);
    return uid.substring(0, n);
  }

  String _resolveNameFromUserDoc(Map<String, dynamic> data) {
    final candidates = <String?>[
      data['name'] as String?,
      data['displayName'] as String?,
      data['fullName'] as String?,
      data['companyName'] as String?,
    ];
    for (final c in candidates) {
      final v = (c ?? '').trim();
      if (v.isNotEmpty) return v;
    }
    final email = ((data['email'] as String?) ?? '').trim();
    if (email.contains('@')) return email.split('@').first;
    return '';
  }
}
