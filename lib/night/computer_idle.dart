import 'dart:ffi';
import 'dart:io' show Platform;

import '../utils/app_logger.dart';

final class _LastInputInfo extends Struct {
  @Uint32()
  external int cbSize;

  @Uint32()
  external int dwTime;
}

/// How long nobody has touched this computer, in whatever program. Null where
/// that is not known.
///
/// A series can run on a second screen all evening, while the person plays a
/// game on the first one.
Duration? computerIdle() {
  if (!Platform.isWindows) return null;
  try {
    return _windowsIdle();
  } catch (error, stackTrace) {
    appLogger.w('Windows does not tell when it was last used', error: error, stackTrace: stackTrace);
    return null;
  }
}

Duration? _windowsIdle() {
  // Memory from Windows itself: nothing else here needs a package for that.
  final kernel32 = DynamicLibrary.open('kernel32.dll');
  final user32 = DynamicLibrary.open('user32.dll');
  final heap = kernel32.lookupFunction<Pointer<Void> Function(), Pointer<Void> Function()>('GetProcessHeap')();
  final allocate = kernel32
      .lookupFunction<
        Pointer<_LastInputInfo> Function(Pointer<Void>, Uint32, IntPtr),
        Pointer<_LastInputInfo> Function(Pointer<Void>, int, int)
      >('HeapAlloc');
  final free = kernel32
      .lookupFunction<
        Int32 Function(Pointer<Void>, Uint32, Pointer<_LastInputInfo>),
        int Function(Pointer<Void>, int, Pointer<_LastInputInfo>)
      >('HeapFree');
  final lastInput = user32
      .lookupFunction<Int32 Function(Pointer<_LastInputInfo>), int Function(Pointer<_LastInputInfo>)>(
        'GetLastInputInfo',
      );
  final ticks = kernel32.lookupFunction<Uint32 Function(), int Function()>('GetTickCount');

  final info = allocate(heap, 0, sizeOf<_LastInputInfo>());
  if (info == nullptr) return null;
  try {
    info.ref.cbSize = sizeOf<_LastInputInfo>();
    if (lastInput(info) == 0) return null;
    // Both count in 32 bits and start again after 49 days.
    return Duration(milliseconds: (ticks() - info.ref.dwTime) & 0xFFFFFFFF);
  } finally {
    free(heap, 0, info);
  }
}
