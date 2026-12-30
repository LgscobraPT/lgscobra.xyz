#ifndef PLEZY_SHARED_MPV_PICTURE_H_
#define PLEZY_SHARED_MPV_PICTURE_H_

#include <mpv/client.h>

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace plezy {
namespace mpv_common {

// A small copy of what the film shows: opaque RGBA, rows packed tight.
struct SmallPicture {
  int width = 0;
  int height = 0;
  std::vector<uint8_t> rgba;

  bool empty() const { return rgba.empty(); }
};

// The film's own picture, without subtitles, in SDR colours.
inline std::vector<std::string> SmallPictureCommand() { return {"screenshot-raw", "video", "bgr0"}; }

// Shrinks the answer to SmallPictureCommand() so that its longer side is at
// most |longest_side|. The full picture is 33 MB for a 4K film and belongs to
// mpv's reply, so this runs on the thread that reply arrives on. Empty when the
// answer holds no picture.
inline SmallPicture ShrinkScreenshot(const mpv_node* result, int longest_side) {
  static constexpr int64_t kLargestSide = 16384;
  // Enough samples of each spot to keep edges smooth without reading them all.
  static constexpr int kSamplesAcross = 4;

  SmallPicture shrunk;
  if (!result || result->format != MPV_FORMAT_NODE_MAP || longest_side <= 0) return shrunk;
  const mpv_node_list* map = result->u.list;
  if (!map || map->num <= 0 || !map->keys || !map->values) return shrunk;

  int64_t width = 0;
  int64_t height = 0;
  int64_t stride = 0;
  const char* format = nullptr;
  const mpv_byte_array* data = nullptr;
  for (int i = 0; i < map->num; i++) {
    const char* key = map->keys[i];
    const mpv_node& value = map->values[i];
    if (!key) continue;
    if (value.format == MPV_FORMAT_INT64) {
      if (strcmp(key, "w") == 0) width = value.u.int64;
      if (strcmp(key, "h") == 0) height = value.u.int64;
      if (strcmp(key, "stride") == 0) stride = value.u.int64;
    } else if (value.format == MPV_FORMAT_STRING && strcmp(key, "format") == 0) {
      format = value.u.string;
    } else if (value.format == MPV_FORMAT_BYTE_ARRAY && strcmp(key, "data") == 0) {
      data = value.u.ba;
    }
  }
  if (width <= 0 || height <= 0 || width > kLargestSide || height > kLargestSide || stride < width * 4) return shrunk;
  if (!format || strcmp(format, "bgr0") != 0 || !data || !data->data) return shrunk;
  if (data->size / static_cast<size_t>(stride) < static_cast<size_t>(height)) return shrunk;

  const int64_t longest = std::max(width, height);
  const int64_t wanted = std::min<int64_t>(longest_side, longest);
  shrunk.width = static_cast<int>(std::max<int64_t>(1, width * wanted / longest));
  shrunk.height = static_cast<int>(std::max<int64_t>(1, height * wanted / longest));
  shrunk.rgba.resize(static_cast<size_t>(shrunk.width) * static_cast<size_t>(shrunk.height) * 4);

  const int64_t step = std::max<int64_t>(1, longest / wanted / kSamplesAcross);
  const auto* source = static_cast<const uint8_t*>(data->data);
  uint8_t* out = shrunk.rgba.data();
  for (int64_t y = 0; y < shrunk.height; y++) {
    const int64_t top = y * height / shrunk.height;
    const int64_t bottom = std::max(top + 1, (y + 1) * height / shrunk.height);
    for (int64_t x = 0; x < shrunk.width; x++) {
      const int64_t left = x * width / shrunk.width;
      const int64_t right = std::max(left + 1, (x + 1) * width / shrunk.width);
      uint32_t blue = 0;
      uint32_t green = 0;
      uint32_t red = 0;
      uint32_t count = 0;
      for (int64_t row = top; row < bottom; row += step) {
        const uint8_t* pixel = source + row * stride + left * 4;
        for (int64_t column = left; column < right; column += step, pixel += step * 4) {
          blue += pixel[0];
          green += pixel[1];
          red += pixel[2];
          ++count;
        }
      }
      *out++ = static_cast<uint8_t>(red / count);
      *out++ = static_cast<uint8_t>(green / count);
      *out++ = static_cast<uint8_t>(blue / count);
      *out++ = 255;
    }
  }
  return shrunk;
}

}  // namespace mpv_common
}  // namespace plezy

#endif  // PLEZY_SHARED_MPV_PICTURE_H_
