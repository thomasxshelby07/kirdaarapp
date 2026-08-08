// Backs the Admin Panel's "Popular Genres" section (PopularGenreEntity on
// the backend) — lets genres shown on the Home page be fully managed
// without a code change: name, icon/image, and display order.
class PopularGenre {
  final String id;
  final String name;
  final String? iconUrl;
  final int sortOrder;

  PopularGenre({
    required this.id,
    required this.name,
    this.iconUrl,
    this.sortOrder = 0,
  });

  factory PopularGenre.fromJson(Map<String, dynamic> json) {
    return PopularGenre(
      id: json['id'].toString(),
      name: json['name'] ?? '',
      iconUrl: json['icon_url'],
      sortOrder: json['sort_order'] ?? 0,
    );
  }
}
