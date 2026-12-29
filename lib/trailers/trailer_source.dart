/// Something the trailer page (assets/trailer/player.html) can play.
sealed class TrailerSource {
  const TrailerSource();

  Map<String, Object> toJson();
}

/// A video on YouTube, shown in YouTube's own embedded player.
class YouTubeTrailer extends TrailerSource {
  const YouTubeTrailer(this.videoId);

  final String videoId;

  @override
  Map<String, Object> toJson() => {'youtube': videoId};

  @override
  bool operator ==(Object other) => other is YouTubeTrailer && other.videoId == videoId;

  @override
  int get hashCode => videoId.hashCode;
}

/// A file on the server: a trailer it keeps next to the title, or a piece of
/// the title itself, [length] long from [start] on.
class FileTrailer extends TrailerSource {
  const FileTrailer(this.url, {this.start = Duration.zero, this.length});

  final String url;
  final Duration start;
  final Duration? length;

  @override
  Map<String, Object> toJson() => {
    'file': url,
    if (start > Duration.zero) 'start': start.inSeconds,
    if (length case final length?) 'length': length.inSeconds,
  };

  @override
  bool operator ==(Object other) => other is FileTrailer && other.url == url;

  @override
  int get hashCode => url.hashCode;
}
