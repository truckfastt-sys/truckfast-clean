import 'package:flutter/material.dart';
import 'package:truckfastapp/components/back_app_bar.dart';
import 'package:truckfastapp/pages/admin_clients_page.dart';
import 'package:truckfastapp/pages/add_part_page.dart';
import 'package:truckfastapp/pages/inventory_page.dart';
import 'package:truckfastapp/pages/admin_orders_page.dart';
import 'package:truckfastapp/pages/my_listings_page.dart';
import 'package:truckfastapp/pages/control_panel_page.dart';
import 'package:truckfastapp/pages/discount_codes_page.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({super.key});

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> with SingleTickerProviderStateMixin {
  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return DefaultTabController(
      length: 8,
      child: Scaffold(
        appBar: BackAppBar(
          title: const Text('Configurações'),
          bottom: TabBar(
            isScrollable: true,
            labelPadding: const EdgeInsets.symmetric(horizontal: 18),
            tabs: const [
              Tab(icon: Icon(Icons.dashboard_customize_outlined), text: 'Painel de controle'),
              Tab(icon: Icon(Icons.group_outlined), text: 'Clientes'),
              Tab(icon: Icon(Icons.add_circle_outline), text: 'Adicionar anúncio'),
              Tab(icon: Icon(Icons.storefront_outlined), text: 'Meus anúncios'),
              Tab(icon: Icon(Icons.inventory_2_outlined), text: 'Estoque'),
              Tab(icon: Icon(Icons.hourglass_bottom_outlined), text: 'Aguardando pagamento'),
              Tab(icon: Icon(Icons.verified_outlined), text: 'Compras finalizadas'),
              Tab(icon: Icon(Icons.sell_outlined), text: 'Descontos'),
            ],
            indicatorColor: cs.primary,
          ),
        ),
        body: const TabBarView(
          children: [
            // Painel de Controle
            ControlPanelPage(embedded: true),
            // Outras abas
            AdminClientsPage(embedded: true),
            AddPartPage(embedded: true),
            MyListingsPage(embedded: true),
            InventoryPage(embedded: true),
            AdminOrdersPage(paymentStatusFilter: 'awaiting_payment', embedded: true),
            AdminOrdersPage(statusFilter: 'completed', embedded: true),
            DiscountCodesPage(embedded: true),
          ],
        ),
      ),
    );
  }
}
