/// A genre of `/discover/genreslider/...`, with backdrop paths of some of its
/// titles.
class SeerrGenre {
  const SeerrGenre({required this.id, required this.name, this.backdropPaths = const []});

  final int id;
  final String name;
  final List<String> backdropPaths;

  static SeerrGenre? fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final name = json['name'];
    if (id is! int || name is! String || name.trim().isEmpty) return null;
    final paths = json['backdrops'];
    return SeerrGenre(
      id: id,
      name: name,
      backdropPaths: [
        if (paths is List)
          for (final path in paths)
            if (path is String && path.isNotEmpty) path,
      ],
    );
  }
}
