#ifndef RUNNER_FLUTTER_WINDOW_H_
#define RUNNER_FLUTTER_WINDOW_H_

#include <flutter/dart_project.h>
#include <flutter/flutter_view_controller.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <string>

#include "opening_sound.h"
#include "win32_window.h"

class FlutterWindow : public Win32Window {
 public:
  // Marks a WM_COPYDATA message that carries an lgscobra:// link (UTF-8).
  static constexpr ULONG_PTR kLinkMessage = 0x4C47534C;
  static constexpr size_t kMaxLinkLength = 2048;

  // [link] is the lgscobra:// link the app was opened with, or empty.
  FlutterWindow(const flutter::DartProject& project, std::string link);
  virtual ~FlutterWindow();

 protected:
  bool OnCreate() override;
  void OnDestroy() override;
  LRESULT MessageHandler(HWND window, UINT const message, WPARAM const wparam, LPARAM const lparam) noexcept override;

 private:
  flutter::DartProject project_;

  std::unique_ptr<flutter::FlutterViewController> flutter_controller_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> window_channel_;

  // Links reach Dart as on Android and Apple: the one that opened the app when
  // Dart asks for it, later ones as they come.
  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> link_channel_;
  std::string initial_link_;

  std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> opening_channel_;
  OpeningSound opening_sound_;

  // Fullscreen state tracking for monitor-aware native fullscreen.
  // Maximize state lives inside `placement_before_fullscreen_.showCmd`.
  bool is_fullscreen_ = false;
  WINDOWPLACEMENT placement_before_fullscreen_{};
  LONG_PTR style_before_fullscreen_ = 0;
  LONG_PTR ex_style_before_fullscreen_ = 0;

  void RegisterWindowChannel();
  void RegisterLinkChannel();
  void RegisterOpeningChannel();
  void SetNativeFullScreen(bool fullscreen);
  void NotifyFullScreenChanged();
};

#endif  // RUNNER_FLUTTER_WINDOW_H_
