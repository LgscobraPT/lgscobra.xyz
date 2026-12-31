#include "opening_sound.h"

#include <windows.h>
// After windows.h, which it needs.
#include <mmsystem.h>

#include <algorithm>
#include <array>
#include <atomic>
#include <chrono>
#include <cstdint>
#include <cstring>
#include <fstream>
#include <iterator>
#include <thread>
#include <vector>

namespace {

using Clock = std::chrono::steady_clock;

struct Wave {
  WAVEFORMATEX format{};
  std::vector<char> data;
};

uint32_t ReadUInt32(const std::vector<char>& bytes, size_t at) {
  uint32_t value = 0;
  std::memcpy(&value, bytes.data() + at, sizeof(value));
  return value;
}

// Finds the format and the sound among the parts of a wave file.
bool ReadWave(const std::wstring& file, Wave& wave) {
  std::ifstream stream(file.c_str(), std::ios::binary);
  if (!stream) return false;
  const std::vector<char> bytes((std::istreambuf_iterator<char>(stream)), std::istreambuf_iterator<char>());
  if (bytes.size() < 12 || std::memcmp(bytes.data(), "RIFF", 4) != 0) return false;
  bool has_format = false;
  size_t at = 12;
  while (at + 8 <= bytes.size()) {
    const size_t size = ReadUInt32(bytes, at + 4);
    const size_t start = at + 8;
    if (size > bytes.size() - start) return false;
    if (std::memcmp(bytes.data() + at, "fmt ", 4) == 0 && size >= 16) {
      std::memcpy(&wave.format, bytes.data() + start, 16);
      has_format =
          wave.format.wFormatTag == WAVE_FORMAT_PCM && wave.format.wBitsPerSample == 16 && wave.format.nBlockAlign > 0;
    } else if (std::memcmp(bytes.data() + at, "data", 4) == 0) {
      wave.data.assign(bytes.data() + start, bytes.data() + start + size);
      return has_format;
    }
    at = start + size + (size & 1);
  }
  return false;
}

}  // namespace

struct OpeningSound::State {
  std::atomic<bool> stop{false};
  Clock::time_point begin = Clock::now();
};

void OpeningSound::Play(const std::wstring& file) {
  Stop();
  state_ = std::make_shared<State>();
  // Never waited for: a device that does not answer must not hold the app.
  std::thread(&OpeningSound::Run, state_, file).detach();
}

void OpeningSound::Stop() {
  if (state_) state_->stop = true;
  state_ = nullptr;
}

void OpeningSound::Run(std::shared_ptr<State> state, std::wstring file) {
  constexpr int kBufferMs = 30;
  constexpr size_t kBuffers = 4;
  constexpr int kFadeBuffers = 2;

  Wave wave;
  if (!ReadWave(file, wave)) return;
  HANDLE done = ::CreateEventW(nullptr, FALSE, FALSE, nullptr);
  if (done == nullptr) return;
  HWAVEOUT device = nullptr;
  if (::waveOutOpen(&device, WAVE_MAPPER, &wave.format, reinterpret_cast<DWORD_PTR>(done), 0, CALLBACK_EVENT) !=
      MMSYSERR_NOERROR) {
    ::CloseHandle(done);
    return;
  }
  ::SetThreadPriority(::GetCurrentThread(), THREAD_PRIORITY_HIGHEST);

  const size_t frame = wave.format.nBlockAlign;
  const size_t frames = wave.data.size() / frame;
  const auto late = std::chrono::duration_cast<std::chrono::milliseconds>(Clock::now() - state->begin).count();
  size_t position = static_cast<size_t>(late) * wave.format.nSamplesPerSec / 1000;
  const size_t buffer_frames = static_cast<size_t>(wave.format.nSamplesPerSec) * kBufferMs / 1000;
  const size_t samples_per_frame = frame / sizeof(int16_t);

  std::array<std::vector<int16_t>, kBuffers> sounds;
  std::array<WAVEHDR, kBuffers> headers{};
  for (size_t i = 0; i < kBuffers; i++) {
    sounds[i].resize(buffer_frames * samples_per_frame);
    headers[i].lpData = reinterpret_cast<LPSTR>(sounds[i].data());
    headers[i].dwBufferLength = static_cast<DWORD>(buffer_frames * frame);
    ::waveOutPrepareHeader(device, &headers[i], sizeof(WAVEHDR));
    headers[i].dwFlags |= WHDR_DONE;
  }

  // Not a click when it has to begin in the middle, nor when it is cut short.
  float volume = position == 0 ? 1.0f : 0.0f;
  int fading = 0;
  bool failed = false;
  while (position < frames && fading < kFadeBuffers && !failed) {
    for (size_t i = 0; i < kBuffers && position < frames && fading < kFadeBuffers; i++) {
      if ((headers[i].dwFlags & WHDR_DONE) == 0) continue;
      const bool stopping = state->stop;
      if (stopping) fading++;
      const float target = stopping ? 1.0f - static_cast<float>(fading) / kFadeBuffers : 1.0f;
      const float step = (target - volume) / static_cast<float>(buffer_frames);
      for (size_t f = 0; f < buffer_frames; f++) {
        volume += step;
        for (size_t s = 0; s < samples_per_frame; s++) {
          int16_t sample = 0;
          if (position + f < frames) {
            std::memcpy(&sample, wave.data.data() + (position + f) * frame + s * sizeof(int16_t), sizeof(sample));
          }
          sounds[i][f * samples_per_frame + s] = static_cast<int16_t>(static_cast<float>(sample) * volume);
        }
      }
      volume = target;
      position += buffer_frames;
      headers[i].dwFlags &= ~static_cast<DWORD>(WHDR_DONE);
      if (::waveOutWrite(device, &headers[i], sizeof(WAVEHDR)) != MMSYSERR_NOERROR) {
        failed = true;
        break;
      }
    }
    // The wait ends by itself if the device is pulled out.
    ::WaitForSingleObject(done, 200);
  }
  if (!failed) {
    for (int waited = 0; waited < 20; waited++) {
      const bool playing = std::any_of(
          headers.begin(), headers.end(), [](const WAVEHDR& header) { return (header.dwFlags & WHDR_DONE) == 0; });
      if (!playing) break;
      ::WaitForSingleObject(done, 50);
    }
  }
  ::waveOutReset(device);
  for (auto& header : headers) ::waveOutUnprepareHeader(device, &header, sizeof(WAVEHDR));
  ::waveOutClose(device);
  ::CloseHandle(done);
}
