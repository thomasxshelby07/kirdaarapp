// Wallet-related models — Coin Packs and Limited Offers are both fully
// Admin Panel-managed (see backend AdminService coin-pack/limited-offer CRUD
// and BillingService.getCoinPacks/getLimitedOffers). Transaction covers both
// Purchase History (type == 'purchase') and Message History (type == 'spend'
// or 'refund') from the same backend table/endpoint.

class CoinPack {
  final String id;
  final int coins;
  final double price;
  final double? originalPrice;
  final bool isPopular;

  CoinPack({
    required this.id,
    required this.coins,
    required this.price,
    this.originalPrice,
    this.isPopular = false,
  });

  factory CoinPack.fromJson(Map<String, dynamic> json) {
    return CoinPack(
      id: json['id'].toString(),
      coins: json['coins'] ?? 0,
      price: double.tryParse(json['price'].toString()) ?? 0,
      originalPrice: json['original_price'] != null ? double.tryParse(json['original_price'].toString()) : null,
      isPopular: json['is_popular'] == true,
    );
  }
}

class LimitedOffer {
  final String id;
  final String title;
  final int coins;
  final double price;
  final double? originalPrice;
  final int? discountPercent;
  final String? imageUrl;
  final DateTime? expiresAt;

  LimitedOffer({
    required this.id,
    required this.title,
    required this.coins,
    required this.price,
    this.originalPrice,
    this.discountPercent,
    this.imageUrl,
    this.expiresAt,
  });

  factory LimitedOffer.fromJson(Map<String, dynamic> json) {
    return LimitedOffer(
      id: json['id'].toString(),
      title: json['title'] ?? '',
      coins: json['coins'] ?? 0,
      price: double.tryParse(json['price'].toString()) ?? 0,
      originalPrice: json['original_price'] != null ? double.tryParse(json['original_price'].toString()) : null,
      discountPercent: json['discount_percent'],
      imageUrl: json['image_url'],
      expiresAt: json['expires_at'] != null ? DateTime.tryParse(json['expires_at']) : null,
    );
  }
}

class CoinTransaction {
  final String id;
  final String type; // 'purchase' | 'spend' | 'refund'
  final int amount;
  final String? reason;
  final DateTime createdAt;

  CoinTransaction({
    required this.id,
    required this.type,
    required this.amount,
    this.reason,
    required this.createdAt,
  });

  factory CoinTransaction.fromJson(Map<String, dynamic> json) {
    return CoinTransaction(
      id: json['id'].toString(),
      type: json['type'] ?? 'spend',
      amount: json['amount'] ?? 0,
      reason: json['reason'],
      createdAt: DateTime.tryParse(json['created_at'] ?? '') ?? DateTime.now(),
    );
  }
}
