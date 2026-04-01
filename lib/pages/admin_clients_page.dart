import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:go_router/go_router.dart';
import 'package:truckfastapp/nav.dart';
import 'package:truckfastapp/models/client.dart';
import 'package:truckfastapp/services/client_repository.dart';
import 'package:truckfastapp/components/empty_state.dart';
import 'package:truckfastapp/components/back_app_bar.dart';

class AdminClientsPage extends StatefulWidget {
  const AdminClientsPage({super.key, this.embedded = false});

  /// When true, builds only the page body without a Scaffold/AppBar,
  /// so it can be embedded inside tabs.
  final bool embedded;

  @override
  State<AdminClientsPage> createState() => _AdminClientsPageState();
}

class _AdminClientsPageState extends State<AdminClientsPage> {
  late final ClientRepository _repo;
  String _query = '';

  /// Detecta o tipo de pessoa do cliente.
  /// Prioriza o campo [personType] quando válido; se não houver, infere pelo
  /// comprimento do documento (CPF=11, CNPJ=14). Retorna 'pf', 'pj' ou 'unknown'.
  String _detectPersonType(Client c) {
    final raw = (c.personType ?? '').trim().toLowerCase();
    if (raw == 'pf' || raw == 'pessoa_fisica' || raw == 'fisica') return 'pf';
    if (raw == 'pj' || raw == 'pessoa_juridica' || raw == 'juridica') return 'pj';
    final doc = (c.document ?? '').replaceAll(RegExp(r'\D'), '');
    if (doc.length == 11) return 'pf';
    if (doc.length == 14) return 'pj';
    return 'unknown';
  }

  Future<List<Client>> _adminFallbackFetch() {
    debugPrint('AdminClientsPage: invoking admin fallback fetchAllOnceWithFallback');
    // Usa um repositório local para evitar qualquer referência nula ao _repo
    final localRepo = ClientRepository(FirebaseFirestore.instance, FirebaseStorage.instance);
    return localRepo.fetchAllOnceWithFallback(limit: 500);
  }

  @override
  void initState() {
    super.initState();
    _repo = ClientRepository(FirebaseFirestore.instance, FirebaseStorage.instance);
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    Widget body = Column(children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
        child: Row(children: [
          Expanded(
            child: TextField(
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'Buscar por nome, e-mail ou telefone',
                border: OutlineInputBorder(),
              ),
              onChanged: (v) => setState(() => _query = v.trim().toLowerCase()),
            ),
          ),
          if (widget.embedded) ...[
            const SizedBox(width: 8),
            FilledButton.icon(onPressed: () => context.push(AppRoutes.editClient), icon: const Icon(Icons.person_add_alt_1), label: const Text('Novo')),
          ],
        ]),
      ),
      Expanded(
        child: StreamBuilder<List<Client>>(
            stream: _repo.streamClients(limit: 500),
            builder: (context, snapshot) {
              // If Firestore denies permission, snapshot.hasError will be true.
              // In that case, fall back to a one-shot admin fetch via HTTPS function.
              if (snapshot.hasError) {
                debugPrint('AdminClientsPage: stream error → using admin fallback list. Error: ${snapshot.error}');
                return FutureBuilder<List<Client>>(
                  future: _adminFallbackFetch(),
                  builder: (context, fsnap) {
                    if (fsnap.connectionState == ConnectionState.waiting) {
                      return const Center(child: CircularProgressIndicator());
                    }
                    if (fsnap.hasError) {
                      return Center(
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: Text(
                            'Falha ao carregar clientes (admin): ${fsnap.error}',
                            textAlign: TextAlign.center,
                          ),
                        ),
                      );
                    }
                    final items = List<Client>.from(fsnap.data ?? const <Client>[]);
                    items.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
                    final filtered = _query.isEmpty
                        ? items
                        : items.where((c) {
                            final t = '${c.name} ${c.email} ${c.phone ?? ''}'.toLowerCase();
                            return t.contains(_query);
                          }).toList(growable: false);
                    if (filtered.isEmpty) {
                      return const EmptyState(
                        icon: Icons.group_outlined,
                        title: 'Nenhum cliente encontrado (admin)',
                        message: 'Você pode cadastrar um novo cliente pelo botão abaixo.',
                      );
                    }
                    final pfCount = filtered.where((c) => _detectPersonType(c) == 'pf').length;
                    final pjCount = filtered.where((c) => _detectPersonType(c) == 'pj').length;
                    final unknown = filtered.length - pfCount - pjCount;
                    return Column(children: [
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        color: cs.surfaceContainerHighest,
                        child: Row(children: [
                          Icon(Icons.admin_panel_settings, color: cs.primary),
                          const SizedBox(width: 8),
                          Expanded(child: Text('Exibindo via fallback de administrador', style: TextStyle(color: cs.primary))),
                        ]),
                      ),
                      Padding(
                        padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                        child: _ClientsSummaryBar(total: filtered.length, pf: pfCount, pj: pjCount, unknown: unknown),
                      ),
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                          itemCount: filtered.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, i) => _ClientTile(
                            client: filtered[i],
                            onEdit: () => context.push(AppRoutes.editClient, extra: filtered[i]),
                            onDelete: () async {
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (_) => AlertDialog(
                                  title: const Text('Excluir cliente?'),
                                  content: Text('Deseja excluir "${filtered[i].name}"? Esta ação não pode ser desfeita.'),
                                  actions: [
                                    TextButton(onPressed: () => context.pop(false), child: const Text('Cancelar')),
                                    FilledButton(onPressed: () => context.pop(true), child: const Text('Excluir')),
                                  ],
                                ),
                              );
                              if (ok == true) {
                                try {
                                  await _repo.delete(filtered[i].id);
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cliente excluído')));
                                  }
                                } catch (e) {
                                  debugPrint('Delete client error: $e');
                                  if (mounted) {
                                    ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao excluir')));
                                  }
                                }
                              }
                            },
        ),
                      ),
                      ),
                    ]);
                  },
                );
              }

              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              // Ensure we have a mutable list before sorting to avoid "Unsupported operation: sort"
              final clients = List<Client>.from(snapshot.data ?? const <Client>[]);
              clients.sort((a, b) => (b.createdAt ?? DateTime(2000)).compareTo(a.createdAt ?? DateTime(2000)));
              final filtered = _query.isEmpty
                  ? clients
                  : clients.where((c) {
                      final t = '${c.name} ${c.email} ${c.phone ?? ''}'.toLowerCase();
                      return t.contains(_query);
                    }).toList(growable: false);
              if (filtered.isEmpty) {
                return const EmptyState(
                  icon: Icons.group_outlined,
                  title: 'Nenhum cliente cadastrado',
                  message: 'Adicione o primeiro cliente com o botão abaixo.',
                );
              }
              final pfCount = filtered.where((c) => _detectPersonType(c) == 'pf').length;
              final pjCount = filtered.where((c) => _detectPersonType(c) == 'pj').length;
              final unknown = filtered.length - pfCount - pjCount;
              return Column(children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
                  child: _ClientsSummaryBar(total: filtered.length, pf: pfCount, pj: pjCount, unknown: unknown),
                ),
                Expanded(
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) => _ClientTile(
                      client: filtered[i],
                      onEdit: () => context.push(AppRoutes.editClient, extra: filtered[i]),
                      onDelete: () async {
                        final ok = await showDialog<bool>(
                          context: context,
                          builder: (_) => AlertDialog(
                            title: const Text('Excluir cliente?'),
                            content: Text('Deseja excluir "${filtered[i].name}"? Esta ação não pode ser desfeita.'),
                            actions: [
                              TextButton(onPressed: () => context.pop(false), child: const Text('Cancelar')),
                              FilledButton(onPressed: () => context.pop(true), child: const Text('Excluir')),
                            ],
                          ),
                        );
                        if (ok == true) {
                          try {
                            await _repo.delete(filtered[i].id);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cliente excluído')));
                            }
                          } catch (e) {
                            debugPrint('Delete client error: $e');
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Falha ao excluir')));
                            }
                          }
                        }
                      },
                    ),
                  ),
                ),
              ]);
            },
          ),
        ),
    ]);

    if (widget.embedded) return body;
    return Scaffold(
      appBar: BackAppBar(
        title: const Text('Cadastro de Clientes'),
        actions: [
          IconButton(
            onPressed: () => context.go(AppRoutes.home),
            icon: Icon(Icons.home_outlined, color: Theme.of(context).colorScheme.secondary),
            tooltip: 'Início',
          )
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => context.push(AppRoutes.editClient),
        icon: Icon(Icons.person_add_alt_1, color: cs.onPrimary),
        label: const Text('Novo Cliente'),
        backgroundColor: cs.primary,
      ),
      body: body,
    );
  }
}

class _ClientTile extends StatelessWidget {
  const _ClientTile({required this.client, required this.onEdit, required this.onDelete});
  final Client client;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Card(
      child: ListTile(
        leading: CircleAvatar(backgroundColor: cs.primary.withValues(alpha: 0.12), child: Icon(Icons.person, color: cs.primary)),
        title: Text(client.name, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          if (client.email.isNotEmpty) Text(client.email),
          if ((client.phone ?? '').isNotEmpty) Text(client.phone!),
        ]),
        trailing: Wrap(spacing: 8, children: [
          IconButton(tooltip: 'Editar', onPressed: onEdit, icon: Icon(Icons.edit, color: cs.secondary)),
          IconButton(tooltip: 'Excluir', onPressed: onDelete, icon: Icon(Icons.delete_outline, color: cs.error)),
        ]),
      ),
    );
  }
}

class _ClientsSummaryBar extends StatelessWidget {
  const _ClientsSummaryBar({required this.total, required this.pf, required this.pj, required this.unknown});
  final int total;
  final int pf;
  final int pj;
  final int unknown;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final textStyle = Theme.of(context).textTheme.bodyMedium;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(12)),
      child: Row(children: [
        Icon(Icons.group_outlined, color: cs.primary),
        const SizedBox(width: 8),
        Text('Total: $total', style: textStyle?.copyWith(fontWeight: FontWeight.w600)),
        const Spacer(),
        _CountPill(icon: Icons.person_outline, label: 'PF', count: pf, color: cs.primary, textColor: cs.onPrimary),
        const SizedBox(width: 8),
        _CountPill(icon: Icons.business_outlined, label: 'PJ', count: pj, color: cs.secondary, textColor: cs.onSecondaryContainer),
        if (unknown > 0) ...[
          const SizedBox(width: 8),
          _CountPill(icon: Icons.help_outline, label: 'N/E', count: unknown, color: cs.tertiary, textColor: cs.onTertiary),
        ],
      ]),
    );
  }
}

class _CountPill extends StatelessWidget {
  const _CountPill({required this.icon, required this.label, required this.count, required this.color, required this.textColor});
  final IconData icon;
  final String label;
  final int count;
  final Color color;
  final Color textColor;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(20)),
        child: Row(children: [
          Icon(icon, size: 16, color: textColor),
          const SizedBox(width: 6),
          Text('$label: $count', style: Theme.of(context).textTheme.labelMedium?.copyWith(color: textColor, fontWeight: FontWeight.w600)),
        ]),
      );
}
