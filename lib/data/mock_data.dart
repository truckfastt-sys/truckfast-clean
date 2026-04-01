import 'package:truckfastapp/models/part.dart';
import 'package:truckfastapp/models/auction.dart';
import 'package:truckfastapp/models/user.dart';

class MockData {
  static final User currentUser = User(
    id: 'u1',
    name: 'Carlos Silva',
    email: 'carlos@transportes.com',
    type: UserType.company,
    companyName: 'Silva Transportes',
    avatarUrl: 'https://i.pravatar.cc/150?u=carlos',
  );

  static final List<Part> parts = [
    Part(
      id: 'p1',
      title: 'Motor Diesel V8 Scania',
      description: 'Motor completo revisado, 450cv, baixo km. Garantia de 3 meses.',
      price: 25000.00,
      imageUrl: 'assets/images/Truck_Engine_gray_1768575624296.jpg',
      sellerName: 'Peças Pesadas LTDA',
      condition: ItemCondition.used,
      category: 'Unidades',
    ),
    Part(
      id: 'p2',
      title: 'Kit Pneus Michelin 295/80',
      description: 'Jogo com 4 pneus novos, nunca rodaram. Alta durabilidade.',
      price: 12000.00,
      imageUrl: 'assets/images/Truck_Tire_black_1768575625183.jpg',
      sellerName: 'Pneus e Cia',
      condition: ItemCondition.newPart,
      category: 'Sensores',
    ),
    Part(
      id: 'p3',
      title: 'Caixa de Câmbio ZF',
      description: 'Caixa 16 marchas, revisada. Serve em Volvo e Mercedes.',
      price: 8500.00,
      imageUrl: 'assets/images/Truck_Transmission_Gearbox_gray_1768575625748.jpg',
      sellerName: 'Rei do Câmbio',
      condition: ItemCondition.refurbished,
      category: 'Modulos',
    ),
    Part(
      id: 'p4',
      title: 'Par de Faróis LED Volvo FH',
      description: 'Faróis originais com DRL em LED. Compatível com modelos 2020+.',
      price: 3200.00,
      imageUrl: 'assets/images/Truck_Headlights_white_1768575626255.jpg',
      sellerName: 'Acessórios Truck',
      condition: ItemCondition.newPart,
      category: 'Chicotes',
    ),
  ];

  static final List<Auction> auctions = [
    Auction(
      id: 'a1',
      title: 'Lote de Peças Scania - Encerramento',
      description: 'Lote contendo diversos filtros, correias e mangueiras originais.',
      currentBid: 1500.00,
      endTime: DateTime.now().add(const Duration(hours: 2, minutes: 30)),
      imageUrl: 'assets/images/Truck_Engine_gray_1768575624296.jpg',
      sellerName: 'Leilão Transportadora Sul',
      bidCount: 12,
    ),
    Auction(
      id: 'a2',
      title: 'Eixo Traseiro Completo MB 1620',
      description: 'Eixo em bom estado, retirado de veículo baixado.',
      currentBid: 4200.00,
      endTime: DateTime.now().add(const Duration(hours: 48)),
      imageUrl: 'assets/images/Truck_Transmission_Gearbox_gray_1768575625748.jpg',
      sellerName: 'Desmanche Legal',
      bidCount: 5,
    ),
    Auction(
      id: 'a3',
      title: 'Kit Aerofólio + Defletores',
      description: 'Peças em fibra, pintura primer. Precisa de reparos leves.',
      currentBid: 800.00,
      endTime: DateTime.now().add(const Duration(minutes: 45)),
      imageUrl: 'assets/images/Truck_Headlights_white_1768575626255.jpg',
      sellerName: 'Oficina do Zé',
      bidCount: 28,
    ),
  ];
}
