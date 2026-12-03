import 'package:flutter/foundation.dart';

import '../models/partner_product.dart';
import '../models/restaurant_model.dart';
import 'restaurant_store.dart';

class PartnerProductStore extends ChangeNotifier {
  PartnerProductStore();

  RestaurantStore? _restaurantStore;
  RestaurantModel? _selectedRestaurant;

  RestaurantModel? get selectedRestaurant => _selectedRestaurant;

  List<PartnerProduct> get selectedRestaurantProducts {
    final restaurant = _selectedRestaurant;
    if (restaurant == null) {
      return const [];
    }
    return productsForRestaurant(restaurant.id);
  }

  void updateRestaurantStore(RestaurantStore store) {
    _restaurantStore = store;
    notifyListeners();
  }

  void selectRestaurant(RestaurantModel restaurant) {
    if (_selectedRestaurant?.id == restaurant.id) {
      return;
    }
    _selectedRestaurant = restaurant;
    // 03/12/2026 (Bloco 5): o realtime dos produtos já não ouve a tabela
    // inteira — ouve a loja do parceiro enquanto ela está selecionada.
    _restaurantStore?.verLojaDoParceiro(restaurant.id);
    notifyListeners();
  }

  void clearSelectedRestaurant() {
    if (_selectedRestaurant == null) {
      return;
    }
    _selectedRestaurant = null;
    _restaurantStore?.verLojaDoParceiro(null);
    notifyListeners();
  }

  List<PartnerProduct> productsForRestaurant(String restaurantId) {
    final store = _restaurantStore;
    if (store == null) {
      return const [];
    }
    return store.partnerProductsForRestaurant(restaurantId);
  }

  /// Adds a product and awaits DB confirmation.
  /// Throws on DB failure (caller should catch and show feedback).
  Future<PartnerProduct> addProduct({
    required String restaurantId,
    required String name,
    required String description,
    required double price,
    required String photoUrl,
    required bool isAvailable,
    required String category,
    double? partnerShelfPrice,
    List<String> allergens = const [],
    bool requiresPrescription = false,
  }) async {
    final store = _restaurantStore;
    if (store == null) {
      throw StateError('Restaurant store is not attached to partner store.');
    }
    // RestaurantStore handles optimistic insert + rollback on failure.
    final product = await store.addPartnerProduct(
      restaurantId: restaurantId,
      name: name,
      description: description,
      price: price,
      partnerShelfPrice: partnerShelfPrice,
      photoUrl: photoUrl,
      isAvailable: isAvailable,
      category: category,
      allergens: allergens,
      requiresPrescription: requiresPrescription,
    );
    notifyListeners();
    return product;
  }

  /// Updates a product and awaits DB confirmation.
  /// Returns false and rolls back local state on DB failure.
  Future<bool> updateProduct({
    required String restaurantId,
    required String productId,
    String? name,
    String? description,
    double? price,
    double? partnerShelfPrice,
    String? photoUrl,
    bool? isAvailable,
    String? category,
    List<String>? allergens,
  }) async {
    final store = _restaurantStore;
    if (store == null) return false;
    final updated = await store.updatePartnerProduct(
      restaurantId: restaurantId,
      productId: productId,
      name: name,
      description: description,
      price: price,
      partnerShelfPrice: partnerShelfPrice,
      photoUrl: photoUrl,
      isAvailable: isAvailable,
      category: category,
      allergens: allergens,
    );
    if (updated) notifyListeners();
    return updated;
  }

  /// Toggles availability and awaits DB confirmation.
  Future<bool> toggleAvailability({
    required String restaurantId,
    required String productId,
    required bool isAvailable,
  }) {
    return updateProduct(
      restaurantId: restaurantId,
      productId: productId,
      isAvailable: isAvailable,
    );
  }

  /// Deletes a product and awaits DB confirmation.
  /// Returns false and rolls back on DB failure.
  Future<bool> deleteProduct({
    required String restaurantId,
    required String productId,
  }) async {
    final store = _restaurantStore;
    if (store == null) return false;
    final deleted = await store.deletePartnerProduct(
      restaurantId: restaurantId,
      productId: productId,
    );
    if (deleted) notifyListeners();
    return deleted;
  }
}
