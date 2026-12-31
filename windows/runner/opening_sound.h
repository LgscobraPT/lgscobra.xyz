#ifndef RUNNER_OPENING_SOUND_H_
#define RUNNER_OPENING_SOUND_H_

#include <memory>
#include <string>

// Plays the sound of the app's opening, a 16-bit wave file, beside the picture.
//
// Opening a sound device can take a while, longest with wireless headphones.
// All of it happens on a thread of its own, and the sound then starts where the
// picture has got to meanwhile. Without a device nothing is heard and nothing
// fails.
class OpeningSound {
 public:
  OpeningSound() = default;
  ~OpeningSound() { Stop(); }

  OpeningSound(const OpeningSound&) = delete;
  OpeningSound& operator=(const OpeningSound&) = delete;

  void Play(const std::wstring& file);

  // Fades out within a few hundredths of a second.
  void Stop();

 private:
  struct State;
  static void Run(std::shared_ptr<State> state, std::wstring file);

  std::shared_ptr<State> state_;
};

#endif  // RUNNER_OPENING_SOUND_H_
