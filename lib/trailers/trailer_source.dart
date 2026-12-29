/// Something the trailer page (assets/trailer/player.html) can play.
sealed class TrailerSource {
  const TrailerSource();

  Map<String, String> toJson();
}

/// A video on YouTube, shown in YouTube's own embedded player.
class YouTubeTrailer extends TrailerSource {
  const YouTubeTrailer(this.videoId);

  final String videoId;

  @override
  Map<String, String> toJson() => {'youtube': videoId};

  @override
  bool operator ==(Object other) => other is YouTubeTrailer && other.videoId == videoId;

  @override
  int get hashCode => videoId.hashCode;
}

/// A trailer the server keeps next to the title.
class FileTrailer extends TrailerSource {
  const FileTrailer(this.url);

  final String url;

  @override
  Map<String, String> toJson() => {'file': url};

  @override
  bool operator ==(Object other) => other is FileTrailer && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
