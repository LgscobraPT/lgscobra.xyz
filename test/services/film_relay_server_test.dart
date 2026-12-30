import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:plezy/services/film_relay_server.dart';

const int _mib = 1024 * 1024;

/// A server with one film, which can misbehave.
class _Source {
  final Uint8List film = Uint8List.fromList(List.generate(6 * _mib + 321, (i) => (i * 31 + (i >> 9)) & 0xFF));
  final List<String> ranges = [];
  final List<String?> keys = [];
  final Set<int> connections = {};
  late final HttpServer _server;

  bool ignoresRanges = false;
  int? status;
  int hangUps = 0;
  Completer<void>? hold;

  Uri get uri => Uri.parse('http://127.0.0.1:${_server.port}/film?token=t');

  Future<void> start() async {
    _server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server.listen((request) => _answer(request).catchError((Object _) {}));
  }

  Future<void> stop() => _server.close(force: true);

  Future<void> _answer(HttpRequest request) async {
    final range = request.headers.value('range')!;
    ranges.add(range);
    keys.add(request.headers.value('x-key'));
    connections.add(request.connectionInfo!.remotePort);
    await hold?.future;
    final response = request.response;
    if (status case final status?) {
      response.statusCode = status;
      return response.close();
    }
    if (ignoresRanges) {
      response.add(film);
      return response.close();
    }
    final parts = range.substring(6).split('-');
    final from = parts[0].isEmpty ? film.length - int.parse(parts[1]) : int.parse(parts[0]);
    final to = parts[0].isEmpty || parts[1].isEmpty ? film.length : (int.parse(parts[1]) + 1).clamp(0, film.length);
    if (from >= film.length) {
      response.statusCode = HttpStatus.requestedRangeNotSatisfiable;
      return response.close();
    }
    response
      ..statusCode = HttpStatus.partialContent
      ..contentLength = to - from
      ..headers.set('content-range', 'bytes $from-${to - 1}/${film.length}');
    if (hangUps > 0 && to - from > 1000) {
      hangUps--;
      response.add(Uint8List.sublistView(film, from, from + 1000));
      await response.flush();
      response.deadline = Duration.zero;
      return;
    }
    response.add(Uint8List.sublistView(film, from, to));
    await response.close();
  }
}

void main() {
  late _Source source;
  late FilmRelayServer relay;
  late HttpClient player;

  setUp(() async {
    source = _Source();
    await source.start();
    relay = FilmRelayServer(source.uri, headers: {'X-Key': 'k'});
    player = HttpClient();
  });

  tearDown(() async {
    player.close(force: true);
    await relay.close();
    await source.stop();
  });

  Future<HttpClientResponse> ask(Uri uri, String range) async {
    final request = await player.getUrl(uri);
    request
      ..followRedirects = false
      ..headers.set('range', range);
    return request.close();
  }

  Future<Uint8List> bytesOf(HttpClientResponse response) async {
    final bytes = BytesBuilder();
    await response.forEach(bytes.add);
    return bytes.takeBytes();
  }

  /// Reads like the player: from [offset] on, and hangs up after [length].
  Future<Uint8List> peek(Uri uri, int offset, int length) async {
    final bytes = BytesBuilder();
    await for (final part in await ask(uri, 'bytes=$offset-')) {
      bytes.add(part);
      if (bytes.length >= length) break;
    }
    return Uint8List.sublistView(bytes.takeBytes(), 0, length);
  }

  test('hands on the film unchanged, all of it and in parts', () async {
    final uri = await relay.start();
    final whole = await ask(uri, 'bytes=0-');
    expect(whole.statusCode, 206);
    expect(whole.contentLength, source.film.length);
    expect(whole.headers.value('content-range'), 'bytes 0-${source.film.length - 1}/${source.film.length}');
    expect(await bytesOf(whole), source.film);

    const from = 3 * _mib + 17;
    expect(await bytesOf(await ask(uri, 'bytes=$from-')), Uint8List.sublistView(source.film, from));
    expect(await bytesOf(await ask(uri, 'bytes=100-4200')), Uint8List.sublistView(source.film, 100, 4201));
    // Across the end, where the index of most films is.
    final last = source.film.length - 5000;
    expect(await bytesOf(await ask(uri, 'bytes=$last-${last + 65535}')), Uint8List.sublistView(source.film, last));
    expect((await ask(uri, 'bytes=${source.film.length}-')).statusCode, 416);
    expect(source.keys.toSet(), {'k'});
  });

  test('a jump takes a connection that is open already', () async {
    final uri = await relay.start();
    await peek(uri, 0, 1000);
    await Future<void>.delayed(const Duration(milliseconds: 100));
    final before = source.connections.length;
    for (final offset in [2 * _mib, 5 * _mib, 1 * _mib]) {
      expect(await peek(uri, offset, 1000), Uint8List.sublistView(source.film, offset, offset + 1000));
    }
    expect(source.connections, hasLength(before));
  });

  test('a spot fetched ahead is there even when the server is not', () async {
    final uri = await relay.start();
    await peek(uri, 0, 1000);
    relay.warm(4 * _mib, 300000);
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(source.ranges, contains('bytes=${4 * _mib}-${4 * _mib + 299999}'));

    source.hold = Completer();
    final jump = await peek(uri, 4 * _mib + 50, 200000).timeout(const Duration(seconds: 2));
    expect(jump, Uint8List.sublistView(source.film, 4 * _mib + 50, 4 * _mib + 200050));
    source.hold!.complete();
  });

  test('of several spots only the last one counts', () async {
    final uri = await relay.start();
    await peek(uri, 0, 1000);
    source.hold = Completer();
    relay
      ..warm(2 * _mib, 1000)
      ..warm(3 * _mib, 1000)
      ..warm(4 * _mib, 1000);
    source.hold!.complete();
    await Future<void>.delayed(const Duration(milliseconds: 200));

    source
      ..hold = Completer()
      ..ranges.clear();
    expect(await peek(uri, 4 * _mib, 1000), Uint8List.sublistView(source.film, 4 * _mib, 4 * _mib + 1000));
    unawaited(peek(uri, 2 * _mib, 1000).catchError((Object _) => Uint8List(0)));
    await Future<void>.delayed(const Duration(milliseconds: 200));
    expect(source.ranges.where((range) => range.startsWith('bytes=${2 * _mib}-')), hasLength(1));
    source.hold!.complete();
  });

  test('asks again when the server hangs up halfway', () async {
    final uri = await relay.start();
    await peek(uri, 0, 1000);
    source.hangUps = 2;
    expect(await bytesOf(await ask(uri, 'bytes=$_mib-')), Uint8List.sublistView(source.film, _mib));
    expect(source.hangUps, 0);
  });

  test('sends the player to the server itself when that is no use here', () async {
    source.ignoresRanges = true;
    var answer = await ask(await relay.start(), 'bytes=0-');
    expect(answer.statusCode, 302);
    expect(answer.headers.value('location'), source.uri.toString());

    await relay.close();
    source
      ..ignoresRanges = false
      ..status = 503;
    relay = FilmRelayServer(source.uri);
    final uri = await relay.start();
    answer = await ask(uri, 'bytes=0-');
    expect(answer.statusCode, 302);

    // And is back as soon as the server is.
    source.status = null;
    expect(await bytesOf(await ask(uri, 'bytes=0-')), source.film);
  });

  test('only answers to its own secret address', () async {
    final uri = await relay.start();
    expect(uri.host, '127.0.0.1');
    expect(uri.path.length, greaterThan(32));
    expect((await ask(uri.replace(path: '/film'), 'bytes=0-')).statusCode, 404);
  });
}
