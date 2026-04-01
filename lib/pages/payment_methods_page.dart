import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:truckfastapp/models/payment_method.dart';
import 'package:truckfastapp/services/payment_repository.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class PaymentMethodsPage extends StatefulWidget {
  const PaymentMethodsPage({super.key});

  @override
  State<PaymentMethodsPage> createState() => _PaymentMethodsPageState();
}

class _PaymentMethodsPageState extends State<PaymentMethodsPage> {
  late final PaymentRepository _repo;

  @override
  void initState() {
    super.initState();
    _repo = PaymentRepository(FirebaseFirestore.instance);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const BackAppBar(title: Text('Formas de pagamento')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _showAddSheet,
        icon: const Icon(Icons.add_card),
        label: const Text('Adicionar'),
      ),
      body: StreamBuilder<List<PaymentMethod>>(
        stream: _repo.streamMethods(),
        builder: (context, snapshot) {
          final items = snapshot.data ?? const <PaymentMethod>[];
          if (snapshot.connectionState == ConnectionState.waiting && items.isEmpty) {
            return const Center(child: CircularProgressIndicator());
          }
          if (items.isEmpty) {
            return EmptyState(
              icon: Icons.credit_card,
              title: 'Nenhuma forma de pagamento',
              message: 'O Pix é gerado automaticamente via PagBank no checkout. Se precisar, você pode adicionar cartões (quando habilitado).',
              primaryAction: EmptyStateAction(label: 'Adicionar forma de pagamento', onPressed: _showAddSheet, icon: Icons.add),
            );
          }
          return ListView.separated(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
            itemCount: items.length,
            separatorBuilder: (_, __) => const SizedBox(height: 12),
            itemBuilder: (context, index) {
              final m = items[index];
              return _PaymentMethodTile(
                method: m,
                onSetDefault: () async {
                  try {
                    await _repo.setDefault(m.id);
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao definir padrão')));
                  }
                },
                onRemove: () async {
                  try {
                    await _repo.remove(m.id);
                  } catch (e) {
                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao remover')));
                  }
                },
              );
            },
          );
        },
      ),
    );
  }

  void _showAddSheet() {
    showModalBottomSheet(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(16))),
      builder: (context) => _AddMethodSheet(onAddCard: _addCard),
    );
  }

  Future<void> _addCard() async {
    // Placeholder: requires gateway integration (Stripe/Mercado Pago) to collect card details securely.
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Integração de cartão necessária (Stripe/Mercado Pago).')),
    );
  }
}

class _PaymentMethodTile extends StatelessWidget {
  const _PaymentMethodTile({required this.method, required this.onSetDefault, required this.onRemove});
  final PaymentMethod method;
  final VoidCallback onSetDefault;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    final isDefault = method.isDefault;
    final theme = Theme.of(context);
    return Card(
      child: ListTile(
        leading: Icon(_iconFor(method.type), color: theme.colorScheme.primary),
        title: Text(method.label, overflow: TextOverflow.ellipsis),
        subtitle: isDefault ? const Text('Padrão') : null,
        trailing: PopupMenuButton<String>(
          onSelected: (v) {
            switch (v) {
              case 'default':
                onSetDefault();
                break;
              case 'remove':
                onRemove();
                break;
            }
          },
          itemBuilder: (context) => [
            if (!isDefault) const PopupMenuItem(value: 'default', child: Text('Definir como padrão')),
            const PopupMenuItem(value: 'remove', child: Text('Remover')),
          ],
        ),
      ),
    );
  }

  IconData _iconFor(PaymentMethodType t) {
    switch (t) {
      case PaymentMethodType.pix:
        return Icons.qr_code_2;
      case PaymentMethodType.boleto:
        return Icons.receipt_long;
      case PaymentMethodType.card:
        return Icons.credit_card;
    }
  }
}

class _AddMethodSheet extends StatelessWidget {
  const _AddMethodSheet({required this.onAddCard});
  final VoidCallback onAddCard;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.credit_card),
              title: const Text('Cartão de crédito/débito'),
              subtitle: const Text('Requer integração com gateway'),
              onTap: onAddCard,
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}
