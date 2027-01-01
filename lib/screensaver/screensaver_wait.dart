/// How long the app has to be left alone before the screensaver comes.
enum ScreensaverWait {
  off(null),
  one(1),
  three(3),
  five(5),
  ten(10),
  twenty(20);

  const ScreensaverWait(this.minutes);

  final int? minutes;

  Duration? get duration => minutes == null ? null : Duration(minutes: minutes!);
}
