import 'package:flutter/widgets.dart';
import 'package:plezy/trailers/trailer_view.dart';

/// Opens at once and remembers what the page was told.
class FakeTrailerView extends TrailerView {
  final List<String> scripts = [];
  bool disposed = false;

  /// What there is to see on the screen; null where that can't be told.
  bool? picture;

  @override
  Future<bool?> hasPicture() async => picture;

  @override
  Future<void> open() async => receive({'event': 'ready'});

  @override
  Widget build(BuildContext context) => const SizedBox.expand(key: Key('trailer'));

  @override
  Future<void> run(String script) async => scripts.add(script);

  void tell(String event) => receive({'event': event});

  @override
  Future<void> dispose() {
    disposed = true;
    return super.dispose();
  }
}
