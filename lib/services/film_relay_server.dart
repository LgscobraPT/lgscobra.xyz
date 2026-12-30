import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

/// Stands between the player and the server for one film.
///
/// The player opens a new connection for every jump, and waits for the
/// handshake and for the first bytes before it can show anything. This asks for
/// the film in pieces over connections that stay open, keeps one of them free
/// for the next jump, and can fetch a spot before the player asks for it, see
/// [warm].
///
/// Whatever goes wrong, the player is sent to the server itself, so it is never
/// worse off than without.
class FilmRelayServer {
  FilmRelayServer(this._source, {this._headers = const {}, HttpClient? client}) : _client = client ?? HttpClient() {
    _client
      ..autoUncompress = false
      ..maxConnectionsPerHost = 6
      ..connectionTimeout = const Duration(seconds: 15)
      ..idleTimeout = const Duration(seconds: 60);
  }

  static const int _kib = 1024;
  static const int _mib = 1024 * _kib;

  /// What the player reads before the film starts, at the front and the back.
  static const int _headBytes = 256 * _kib;
  static const int _tailBytes = 96 * _kib;

  static const int _smallestPiece = 256 * _kib;
  static const int _largestPiece = 8 * _mib;

  /// How long one piece may take. A jump gives up the rest of it, and that rest
  /// is all that can still stand in the way of what the jump needs.
  static const Duration _pieceTime = Duration(seconds: 2);

  /// A disk that has to wake up can take long, but once bytes come they keep
  /// coming. After this the rest is asked for again.
  static const Duration _answerTime = Duration(seconds: 30);
  static const Duration _stallTime = Duration(seconds: 10);

  static const int _connections = 3;
  static const int _keptWarm = 3;

  final Uri _source;
  final Map<String, String> _headers;
  final HttpClient _client;

  HttpServer? _server;
  String _path = '';
  bool _closed = false;

  int? _size;
  _Piece? _head;
  _Piece? _tail;
  final List<_Piece> _warm = [];
  _Piece? _warming;
  ({int offset, int length})? _wanted;
  bool _warmFirst = false;
  _Reader? _reader;
  int _active = 0;

  /// What the line does, from the last pieces: bytes in a second, and the time
  /// from asking to the first byte.
  double? _speed;
  Duration _delay = const Duration(milliseconds: 300);

  int _bytesIn(Duration time) => ((_speed ?? 0) * time.inMicroseconds / Duration.microsecondsPerSecond).round();

  int get _pieceLength => _bytesIn(_pieceTime).clamp(_smallestPiece, _largestPiece);

  /// Starts listening, and starts fetching the two ends of the film. The
  /// address is only good on this computer, and only for who knows it.
  Future<Uri> start() async {
    final random = Random.secure();
    _path = '/${List.generate(16, (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0')).join()}';
    final server = _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server
      ..autoCompress = false
      ..listen((request) => unawaited(_serve(request)), onError: (_) {});
    _head = _fetch(0, _headBytes);
    _tail = _fetch(null, _tailBytes);
    _keepSpare();
    return Uri(scheme: 'http', host: server.address.address, port: server.port, path: _path);
  }

  Future<void> close() async {
    _closed = true;
    _reader?.stop();
    _client.close(force: true);
    await _server?.close(force: true);
  }

  /// Fetches [length] bytes from [offset] on, for a jump that may come. Only
  /// the last spot asked for counts. With [first] the film waits meanwhile,
  /// which it can as long as enough of it is there.
  void warm(int offset, int length, {bool first = false}) {
    if (_closed || _covering(offset) != null) return;
    _wanted = (offset: offset, length: length);
    _warmFirst = first;
    final busy = _warming;
    if (busy != null && !busy.isDone) {
      if (busy.received * 2 >= busy.length) return;
      _cancel(busy);
    }
    _warmNext();
  }

  void _warmNext() {
    final wanted = _wanted;
    if (wanted == null || _closed) return;
    _wanted = null;
    final piece = _warming = _fetch(wanted.offset, wanted.length);
    _warm.add(piece);
    if (_warm.length > _keptWarm) _warm.removeAt(0);
    unawaited(
      piece.done.then((_) {
        if (piece.failed) _warm.remove(piece);
        if (identical(_warming, piece)) _warming = null;
        if (_warming == null) _warmNext();
      }),
    );
  }

  _Piece? _covering(int offset) {
    for (final piece in [?_head, ?_tail, ..._warm.reversed]) {
      if (!piece.failed && piece.covers(offset)) return piece;
    }
    return null;
  }

  Future<void> _serve(HttpRequest request) async {
    final response = request.response;
    if (request.uri.path != _path || (request.method != 'GET' && request.method != 'HEAD')) {
      response.statusCode = HttpStatus.notFound;
      return response.close().catchError((Object _) {});
    }
    final range = RegExp(
      r'^bytes=(\d+)-(\d*)$',
    ).firstMatch(request.headers.value(HttpHeaders.rangeHeader) ?? 'bytes=0-');
    final from = int.tryParse(range?.group(1) ?? '');
    final to = int.tryParse(range?.group(2) ?? '');

    _Reader? reader;
    try {
      if (from == null) throw const HttpException('range');
      // An open end is the player, which reads in one place at a time. It is
      // done with the last one.
      reader = _Reader(this, from, to == null ? null : to + 1);
      if (to == null) {
        _reader?.stop();
        _reader = reader;
        final warming = _warming;
        // Unless this only looks something up in what is already here.
        if (warming != null && _covering(from) == null) {
          _wanted = null;
          _cancel(warming);
        }
      }
      final size = await reader.open();
      if (from >= size) {
        response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
        response.headers.set(HttpHeaders.contentRangeHeader, 'bytes */$size');
        return await response.close();
      }
      final end = to == null ? size : min(to + 1, size);
      response
        ..bufferOutput = false
        ..statusCode = HttpStatus.partialContent
        ..contentLength = end - from
        ..headers.set(HttpHeaders.contentTypeHeader, 'application/octet-stream')
        ..headers.set(HttpHeaders.acceptRangesHeader, 'bytes')
        ..headers.set(HttpHeaders.contentRangeHeader, 'bytes $from-${end - 1}/$size');
      if (request.method == 'GET' && !await reader.copyTo(response, end)) {
        response.deadline = Duration.zero;
        return;
      }
      await response.close();
    } catch (_) {
      await _giveUp(response);
    } finally {
      reader?.stop();
      if (identical(_reader, reader)) _reader = null;
    }
  }

  /// To the server itself. In the middle of an answer only hanging up is left:
  /// the player then asks again from there.
  Future<void> _giveUp(HttpResponse response) async {
    try {
      response
        ..contentLength = 0
        ..statusCode = HttpStatus.found
        ..headers.set(HttpHeaders.locationHeader, _source.toString());
      await response.close();
    } catch (_) {
      response.deadline = Duration.zero;
    }
  }

  /// Asks for [length] bytes from [offset] on, or for the last [length] ones.
  _Piece _fetch(int? offset, int length) {
    final piece = _Piece(offset, length);
    unawaited(_fill(piece));
    return piece;
  }

  Future<void> _fill(_Piece piece) async {
    _active++;
    try {
      final offset = piece.start;
      // Once more when a connection that was kept open turns out to be gone.
      for (var attempt = 0; ; attempt++) {
        try {
          final request = await _client.getUrl(_source);
          if (piece.isDone) return request.abort();
          _headers.forEach((name, value) => request.headers.set(name, value));
          request.headers.set(
            HttpHeaders.rangeHeader,
            offset == null ? 'bytes=-${piece.length}' : 'bytes=$offset-${offset + piece.length - 1}',
          );
          final asked = Stopwatch()..start();
          final response = await request.close().timeout(_answerTime);
          if (piece.length > 1) _delay = asked.elapsed;
          await _receive(piece, response);
          return;
        } on HttpException {
          if (attempt > 0 || piece.received > 0 || piece.isDone) rethrow;
        }
      }
    } catch (_) {
      piece.fail();
    } finally {
      _active--;
    }
  }

  Future<void> _receive(_Piece piece, HttpClientResponse response) async {
    final range = RegExp(
      r'^bytes (\d+)-(\d+)/(\d+)$',
    ).firstMatch(response.headers.value(HttpHeaders.contentRangeHeader) ?? '');
    final start = int.tryParse(range?.group(1) ?? '');
    final last = int.tryParse(range?.group(2) ?? '');
    final size = int.tryParse(range?.group(3) ?? '');
    final asked = piece.start;
    final usable =
        response.statusCode == HttpStatus.partialContent &&
        start != null &&
        last != null &&
        size != null &&
        (asked == null || asked == start) &&
        // Another file in its place: what was read so far is of no use.
        (_size == null || _size == size);
    if (!usable || piece.isDone) {
      piece.fail();
      await response.listen(null).cancel();
      return;
    }
    _size = size;
    piece.begin(start, last + 1);
    final receiving = Stopwatch()..start();
    await piece.fill(response);
    if (piece.received >= 64 * _kib) {
      final speed = piece.received * Duration.microsecondsPerSecond / max(1, receiving.elapsedMicroseconds);
      _speed = _speed == null ? speed : (_speed! + speed) / 2;
    }
    // Not at once: the jump that this was given up for comes first, and takes
    // the connection that is free.
    if (piece.cancelled) Timer(const Duration(milliseconds: 300), _keepSpare);
  }

  /// Gives up on the rest of [piece], unless it is nearly there: a new
  /// connection would take longer than that.
  void _cancel(_Piece piece) {
    if (piece.received > 0 && piece.length - piece.received <= _bytesIn(_delay)) return;
    piece.cancel();
  }

  /// Opens connections in place of those just given up, so that the next jump
  /// finds one that is ready.
  void _keepSpare() {
    if (_closed) return;
    for (var i = _active; i <= _connections; i++) {
      _fetch(0, 1);
    }
  }
}

/// A stretch of the film, filled from the front while others already read it.
class _Piece {
  _Piece(this.start, this.length);

  /// Null for the end of a film whose size is not known yet.
  int? start;
  int length;
  final List<Uint8List> _parts = [];
  final List<int> _partStarts = [];
  int received = 0;
  bool failed = false;
  bool cancelled = false;
  final Completer<void> _begun = Completer<void>();
  final Completer<void> _done = Completer<void>();
  Completer<void>? _more;
  StreamSubscription<List<int>>? _filling;
  Completer<void>? _filled;

  bool get isDone => _done.isCompleted;

  /// Once the server has said which bytes these are, or that it has none.
  Future<void> get begun => _begun.future;
  Future<void> get done => _done.future;

  int get end => start! + length;

  bool covers(int offset) {
    final start = this.start;
    return start != null && offset >= start && offset < start + length;
  }

  void begin(int start, int end) {
    this.start = start;
    length = end - start;
    if (!_begun.isCompleted) _begun.complete();
  }

  Future<void> fill(Stream<List<int>> source) {
    final filled = _filled = Completer<void>();
    _filling = source
        .timeout(FilmRelayServer._stallTime)
        .listen(
          (part) {
            final bytes = part is Uint8List ? part : Uint8List.fromList(part);
            _parts.add(bytes);
            _partStarts.add(start! + received);
            received += bytes.length;
            _wake();
          },
          onError: (_) => _settle(failed: true),
          onDone: () => _settle(failed: received < length),
          cancelOnError: true,
        );
    return filled.future;
  }

  void fail() => _settle(failed: true);

  void cancel() {
    if (isDone) return;
    cancelled = true;
    unawaited(_filling?.cancel());
    _settle(failed: true);
  }

  void _settle({required bool failed}) {
    if (isDone) return;
    this.failed = failed;
    _done.complete();
    if (!_begun.isCompleted) _begun.complete();
    _filled?.complete();
    _wake();
  }

  void _wake() {
    final more = _more;
    _more = null;
    more?.complete();
  }

  /// The bytes from [offset] on that came in together, once they are here. Null
  /// when they won't come.
  Future<Uint8List?> next(int offset) async {
    while (offset >= start! + received) {
      if (isDone) return null;
      await (_more ??= Completer<void>()).future;
    }
    var low = 0;
    var high = _parts.length - 1;
    while (low < high) {
      final middle = (low + high + 1) >> 1;
      if (_partStarts[middle] <= offset) {
        low = middle;
      } else {
        high = middle - 1;
      }
    }
    return Uint8List.sublistView(_parts[low], offset - _partStarts[low]);
  }
}

/// One answer to the player: from [_from] on, a piece at a time, with the next
/// one on its way before the last one ends.
class _Reader {
  _Reader(this._relay, this._from, this._to);

  static const int _attempts = 3;

  final FilmRelayServer _relay;
  final int _from;
  final int? _to;
  _Piece? _piece;
  _Piece? _next;
  bool _stopped = false;

  /// Finds or asks for the first bytes. Returns how large the film is.
  Future<int> open() async {
    var piece = _relay._covering(_from);
    if (piece == null && _relay._size == null) {
      // The very first question can be about a part that is on its way.
      await _relay._tail?.begun;
      piece = _relay._covering(_from);
    }
    _piece = piece ??= _ask(_from);
    await piece.begun;
    final size = _relay._size;
    if (size == null || (piece.failed && _from < size)) throw const HttpException('no answer');
    return size;
  }

  /// Resolves once nothing more urgent is on its way.
  Future<void> _turn() async {
    while (_relay._warmFirst && !_stopped) {
      final warming = _relay._warming;
      if (warming == null) return;
      await warming.done;
    }
  }

  _Piece _ask(int offset) {
    final limit = _to ?? _relay._size;
    final length = limit == null ? _relay._pieceLength : min(_relay._pieceLength, max(1, limit - offset));
    return _relay._fetch(offset, length);
  }

  /// Tells whether everything up to [end] was handed over: not when another
  /// question came first.
  Future<bool> copyTo(HttpResponse response, int end) async {
    var offset = _from;
    var failures = 0;
    while (offset < end) {
      final piece = _piece!;
      final part = await piece.next(offset);
      if (_stopped) return false;
      if (part == null) {
        if (offset < piece.end && ++failures > _attempts) throw const HttpException('incomplete');
        await _advance(offset);
        if (_stopped) return false;
        continue;
      }
      failures = 0;
      final wanted = min(part.length, end - offset);
      offset += wanted;
      // Late enough that it does not slow down what is needed now.
      final waits = _relay._warmFirst && _relay._warming != null;
      final left = piece.length - piece.received;
      if (_next == null && !waits && piece.end < end && left <= _relay._bytesIn(_relay._delay * 1.5)) {
        _next = _relay._covering(piece.end) ?? _ask(piece.end);
      }
      response.add(Uint8List.sublistView(part, 0, wanted));
      await response.flush();
      if (_stopped) return false;
    }
    return true;
  }

  Future<void> _advance(int offset) async {
    final next = _next;
    _next = null;
    if (next != null && !next.failed && next.covers(offset)) {
      _piece = next;
      return;
    }
    await _turn();
    if (!_stopped) _piece = _relay._covering(offset) ?? _ask(offset);
  }

  void stop() {
    if (_stopped) return;
    _stopped = true;
    for (final piece in [?_piece, ?_next]) {
      if (identical(piece, _relay._head) || identical(piece, _relay._tail) || _relay._warm.contains(piece)) continue;
      _relay._cancel(piece);
    }
  }
}
