import 'package:flutter/material.dart';

/// Un'icona che l'utente può assegnare a una categoria.
class CategoryIconOption {
  /// Nome salvato dal backend.
  final String key;
  final String label;
  final IconData icon;

  const CategoryIconOption(this.key, this.label, this.icon);
}

/// Icone delle categorie.
///
/// Il backend salva solo il nome dell'icona: la corrispondenza con il glifo
/// sta qui, in un posto solo, perché la stessa categoria compare nei
/// movimenti, nei report e nella scelta della categoria.
class CategoryIcons {
  static const List<CategoryIconOption> selectable = [
    CategoryIconOption(
        'shopping_cart', 'Spesa', Icons.shopping_basket_outlined),
    CategoryIconOption('home', 'Casa', Icons.home_outlined),
    CategoryIconOption(
        'directions_car', 'Trasporti', Icons.directions_car_outlined),
    CategoryIconOption(
        'local_hospital', 'Salute', Icons.medical_services_outlined),
    CategoryIconOption('movie', 'Svago', Icons.play_circle_outline_rounded),
    CategoryIconOption('shopping_bag', 'Shopping', Icons.shopping_bag_outlined),
    CategoryIconOption('receipt_long', 'Bollette', Icons.receipt_long_outlined),
    CategoryIconOption('restaurant', 'Ristoranti', Icons.restaurant_rounded),
    CategoryIconOption('flight', 'Viaggi', Icons.flight_rounded),
    CategoryIconOption('fitness_center', 'Sport', Icons.fitness_center_rounded),
    CategoryIconOption('school', 'Istruzione', Icons.school_outlined),
    CategoryIconOption('pets', 'Animali', Icons.pets_rounded),
    CategoryIconOption('card_giftcard', 'Regali', Icons.card_giftcard_rounded),
    CategoryIconOption('savings', 'Risparmio', Icons.savings_outlined),
    CategoryIconOption('payments', 'Stipendio', Icons.payments_outlined),
  ];

  /// Nomi usati dalle versioni precedenti dell'app: le categorie già create
  /// devono continuare a mostrare un'icona sensata.
  static const Map<String, IconData> _storiche = {
    'local_gas_station': Icons.local_gas_station_outlined,
    'hotel': Icons.hotel_outlined,
    'local_cafe': Icons.local_cafe_outlined,
    'train': Icons.train_outlined,
  };

  static IconData of(String? key) {
    for (final o in selectable) {
      if (o.key == key) return o.icon;
    }
    return _storiche[key] ?? Icons.category_outlined;
  }
}
