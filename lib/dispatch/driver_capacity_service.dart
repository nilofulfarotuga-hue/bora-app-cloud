import '../models/driver_model.dart';
import '../models/order_model.dart';

class DriverCapacityService {
  /// Maximum concurrent orders a driver may carry across all service types.
  static const int maxBatchOrders = 3;

  DriverCapacityService({
    // Legacy named params kept for API compatibility — no longer used.
    double partnerRadiusMeters = 800,
    int partnerMaxOrders = 2,
    int nonPartnerMaxOrders = 3,
  });

  /// Returns true when [order] can be assigned to [driver].
  ///
  /// Rules:
  /// - Driver must be online.
  /// - Up to [maxBatchOrders] concurrent orders allowed.
  /// - A Favor (errand) can ride along with normal orders; never two Favores.
  /// - Dispatch engine (server) decides assignment via FIFO ≤ 200 m + distance.
  bool canAssignOrder(DriverModel driver, OrderModel order) {
    if (!driver.isOnline) return false;
    final assignments = driver.activeAssignments;
    if (assignments.isEmpty) return true;
    if (assignments.length >= maxBatchOrders) return false;
    // [31/12/2026] Igual ao servidor desde 14/12 (ordem do Danilo): um Favor
    // junta-se a pedidos normais, nos dois sentidos. Só nunca 2 Favores
    // juntos. A regra antiga (Favor bloqueia tudo) ficou aqui esquecida: a
    // oferta tocava e o botão Aceitar falhava sem chegar a chamar o servidor.
    if (order.serviceType == OrderServiceType.errand &&
        assignments.any((a) => a.serviceType == OrderServiceType.errand)) {
      return false;
    }
    return true;
  }

  /// Returns true when [driver] should be prioritised for [order] because
  /// they already carry an order from the same vendor.
  bool shouldPrioritize(OrderModel order, DriverModel driver) {
    final vendorName = order.vendorName;
    if (vendorName == null) return false;
    return driver.activeAssignments.any(
      (info) => info.vendorName != null && info.vendorName == vendorName,
    );
  }
}
