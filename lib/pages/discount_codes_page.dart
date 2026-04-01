import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:provider/provider.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/utils/time_utils.dart';
import 'package:truckfastapp/models/discount_code.dart';
import 'package:truckfastapp/services/discount_code_repository.dart';
import 'package:truckfastapp/state/app_state.dart';

class DiscountCodesPage extends StatefulWidget {
  const DiscountCodesPage({super.key, this.embedded = false});

  /// Quando true, renderiza apenas o corpo (sem Scaffold/AppBar) para uso em abas.
  final bool embedded;

  @override
  State<DiscountCodesPage> createState() => _DiscountCodesPageState();
}

class _DiscountCodesPageState extends State<DiscountCodesPage> {
  late final DiscountCodeRepository _repo;
  final _codeCtrl = TextEditingController();
  final _percentCtrl = TextEditingController();
  DateTime? _validDay;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _repo = DiscountCodeRepository(FirebaseFirestore.instance);
  }

  @override
  void dispose() {
    _codeCtrl.dispose();
    _percentCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = context.watch<AppState>();
    final theme = Theme.of(context);
    final fmt = DateFormat('dd/MM/yyyy', 'pt_BR');
    final isAdmin = state.currentUser.isAdmin && state.adminMode;
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
      children: [
          if (!isAdmin)
            Card(
              color: theme.colorScheme.surfaceContainerHighest,
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Row(children: [
                  Icon(Icons.lock_outline, color: theme.colorScheme.primary),
                  const SizedBox(width: 12),
                  Expanded(child: Text('Somente administradores podem criar códigos de desconto.', style: theme.textTheme.bodyMedium)),
                ]),
              ),
            ),
          if (isAdmin)
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Criar código de desconto', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 12),
                  Row(children: [
                    Expanded(
                      child: TextField(
                        controller: _codeCtrl,
                        textCapitalization: TextCapitalization.characters,
                        decoration: const InputDecoration(labelText: 'Código (ex.: TRUCK10)'),
                      ),
                    ),
                    const SizedBox(width: 8),
                    OutlinedButton.icon(
                      onPressed: _generateCode,
                      icon: const Icon(Icons.auto_awesome),
                      label: const Text('Gerar'),
                    )
                  ]),
                  const SizedBox(height: 12),
                  Row(children: [
                    SizedBox(
                      width: 140,
                      child: TextField(
                        controller: _percentCtrl,
                        keyboardType: TextInputType.number,
                        decoration: const InputDecoration(labelText: 'Percentual (%)'),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: _pickDay,
                        icon: const Icon(Icons.event),
                        label: Text(_validDay == null ? 'Selecionar dia' : 'Válido até: ${fmt.format(_validDay!)}'),
                      ),
                    ),
                  ]),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _saving ? null : _create,
                    icon: _saving
                        ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.check),
                    label: Text(_saving ? 'Criando…' : 'Criar código'),
                  ),
                ]),
              ),
            ),
          const SizedBox(height: 16),
          Text('Códigos existentes', style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          StreamBuilder<List<DiscountCode>>(
            stream: _repo.streamAll(),
            builder: (context, snapshot) {
              final items = snapshot.data ?? const <DiscountCode>[];
              if (items.isEmpty) {
                return Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Row(children: [
                      Icon(Icons.info_outline, color: theme.colorScheme.primary),
                      const SizedBox(width: 12),
                      const Expanded(child: Text('Nenhum código criado ainda.')),
                    ]),
                  ),
                );
              }
              return Column(children: items.map((c) {
                final expired = c.isExpired;
                final label = '${c.code} • ${c.percent}% • até ${fmt.format(TimeUtils.toSaoPaulo(c.validUntil))}';
                return Card(
                  child: ListTile(
                    leading: Icon(expired ? Icons.event_busy : Icons.sell_outlined, color: expired ? Colors.red : theme.colorScheme.primary),
                    title: Text(label),
                    subtitle: Text(c.active ? (expired ? 'Expirado' : 'Ativo') : 'Desativado'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (v) async {
                        if (v == 'toggle') {
                          try {
                            await _repo.update(c.id, {'active': !c.active});
                          } catch (e) {
                            debugPrint('toggle active failed: $e');
                          }
                        } else if (v == 'delete') {
                          try {
                            await _repo.delete(c.id);
                          } catch (e) {
                            debugPrint('delete code failed: $e');
                          }
                        }
                      },
                      itemBuilder: (context) => [
                        PopupMenuItem(value: 'toggle', child: Text(c.active ? 'Desativar' : 'Ativar')),
                        const PopupMenuItem(value: 'delete', child: Text('Excluir')),
                      ],
                    ),
                  ),
                );
              }).toList());
            },
          ),
      ],
    );

    if (widget.embedded) return body;

    return Scaffold(
      appBar: const BackAppBar(title: Text('Configurações · Descontos')),
      body: body,
    );
  }

  void _generateCode() {
    final now = DateTime.now();
    final part = now.millisecondsSinceEpoch.toRadixString(36).toUpperCase().substring(4);
    setState(() => _codeCtrl.text = 'TRUCK$part');
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _validDay ?? now,
      firstDate: DateTime(now.year - 1),
      lastDate: DateTime(now.year + 3),
      helpText: 'Selecione o dia de validade',
      locale: const Locale('pt', 'BR'),
    );
    if (picked != null) {
      // Set to end-of-day 23:59:59 local
      setState(() => _validDay = DateTime(picked.year, picked.month, picked.day, 23, 59, 59));
    }
  }

  Future<void> _create() async {
    try {
      final code = _codeCtrl.text.trim().toUpperCase();
      final p = int.tryParse(_percentCtrl.text.trim());
      final day = _validDay;
      if (code.isEmpty || p == null || p < 1 || p > 100 || day == null) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Preencha código, percentual (1-100) e data.')));
        return;
      }
      setState(() => _saving = true);
      await _repo.create(code: code, percent: p, validUntil: day);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Código criado.')));
      setState(() {
        _codeCtrl.clear();
        _percentCtrl.clear();
        _validDay = null;
      });
    } catch (e) {
      debugPrint('create code failed: $e');
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao criar. Verifique permissões e tente novamente.')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}
