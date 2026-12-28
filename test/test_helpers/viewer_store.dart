import 'package:plezy/profiles/viewer_history.dart';

/// The rows a server account keeps, in memory.
class MemoryViewerStore implements ViewerStore {
  MemoryViewerStore({this.broken = false});

  final bool broken;
  final Map<String, Map<String, String>> rows = {};
  int writes = 0;

  @override
  Future<Map<String, String>> readViewerRow(String rowId) async {
    if (broken) throw StateError('unreachable');
    return {...?rows[rowId]};
  }

  @override
  Future<void> writeViewerRow(String rowId, Map<String, String> values) async {
    if (broken) throw StateError('unreachable');
    writes++;
    rows[rowId] = {...values};
  }
}
