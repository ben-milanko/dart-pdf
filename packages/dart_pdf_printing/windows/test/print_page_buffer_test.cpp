#include "../print_page_buffer.h"

#include <algorithm>
#include <cassert>
#include <cstdint>
#include <vector>

#ifdef _WIN32
#include <windows.h>
#include <compressapi.h>
#endif

int main() {
  // A mixed sheet: one compressible block and an incompressible tail.
  std::vector<uint8_t> source(PrintPageBuffer::kBlockSize + 127, 77);
  for (size_t i = PrintPageBuffer::kBlockSize; i < source.size(); ++i)
    source[i] = static_cast<uint8_t>(i);
  auto encode =
      [](const uint8_t* in, size_t size, uint8_t* out, size_t capacity) {
        if (size < 2 || capacity == 0 ||
            !std::all_of(in, in + size, [&](uint8_t byte) {
              return byte == *in;
            }))
          return size_t{0};
        *out = *in;
        return size_t{1};
      };
  auto decode =
      [](const uint8_t* in, size_t size, uint8_t* out, size_t capacity) {
        if (size != 1) return false;
        std::fill(out, out + capacity, *in);
        return true;
      };

  PrintPageBuffer sheet;
  assert(!sheet.Pack({}, 1024, encode));
  assert(sheet.Pack(source, 1024, encode));
  assert(sheet.retained_bytes() < 1024);
  std::vector<uint8_t> output;
  assert(sheet.Unpack(&output, decode));
  assert(output == source);

  // An over-budget page must not replace an already retained page.
  assert(!sheet.Pack(source, 80, encode));
  assert(sheet.Unpack(&output, decode));
  assert(output == source);
  assert(!sheet.Unpack(&output,
                       [](const uint8_t*, size_t, uint8_t*, size_t) {
                         return false;
                       }));

  // No codec available: we may retain raw bytes within the same job budget.
  PrintPageBuffer raw;
  auto unavailable = [](const uint8_t*, size_t, uint8_t*, size_t) {
    return size_t{0};
  };
  assert(!raw.Pack(source, 1024, unavailable));
  assert(raw.Pack(source, source.size() + 256, unavailable));
  assert(raw.Unpack(&output, decode));
  assert(output == source);

#ifdef _WIN32
  COMPRESSOR_HANDLE compressor = nullptr;
  DECOMPRESSOR_HANDLE decompressor = nullptr;
  assert(::CreateCompressor(COMPRESS_ALGORITHM_XPRESS_HUFF, nullptr, &compressor));
  assert(::CreateDecompressor(COMPRESS_ALGORITHM_XPRESS_HUFF, nullptr,
                              &decompressor));
  PrintPageBuffer native;
  assert(native.Pack(source, 16 * 1024,
                     [&](const uint8_t* in, size_t size, uint8_t* out,
                         size_t capacity) {
                       SIZE_T written = 0;
                       return ::Compress(compressor, in, size, out, capacity,
                                         &written)
                                  ? static_cast<size_t>(written)
                                  : size_t{0};
                     }));
  assert(native.Unpack(
      &output, [&](const uint8_t* in, size_t size, uint8_t* out,
                   size_t capacity) {
        SIZE_T written = 0;
        return ::Decompress(decompressor, in, size, out, capacity, &written) &&
               written == capacity;
      }));
  assert(output == source);
  ::CloseDecompressor(decompressor);
  ::CloseCompressor(compressor);
#endif
}
