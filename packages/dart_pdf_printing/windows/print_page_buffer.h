#ifndef DART_PDF_PRINTING_PRINT_PAGE_BUFFER_H_
#define DART_PDF_PRINTING_PRINT_PAGE_BUFFER_H_

#include <algorithm>
#include <cstddef>
#include <cstdint>
#include <cstring>
#include <new>
#include <utility>
#include <vector>

// Lossless per-sheet storage. Windows print jobs receive every page before
// StartDoc, so keeping raw BGR pixel runs for the entire job can exhaust the
// process even when the source PDF is small. Only the sheet being sent is
// expanded. The codec is injected so size/accounting can be tested anywhere.
class PrintPageBuffer {
 public:
  static constexpr size_t kBlockSize = size_t{1} << 20;
  static constexpr size_t kMaxSheetBytes = size_t{384} << 20;
  static constexpr size_t kMaxBufferedBytes = size_t{512} << 20;

  // The encoder returns 0 for a block that cannot be compressed into the
  // supplied capacity. The original bytes are then retained.
  template <typename Encoder>
  bool Pack(const std::vector<uint8_t>& input, size_t remaining, Encoder encode) {
    if (input.empty() || input.size() > kMaxSheetBytes) return false;
    PrintPageBuffer next;
    next.original_ = input.size();
    try {
      const size_t block_count = (input.size() + kBlockSize - 1) / kBlockSize;
      if (block_count > remaining / sizeof(Block)) return false;
      next.blocks_.reserve(block_count);
      next.retained_ = next.blocks_.capacity() * sizeof(Block);
      if (next.retained_ > remaining) return false;
      std::vector<uint8_t> scratch(std::min(kBlockSize, input.size()));
      for (size_t offset = 0; offset < input.size();) {
        const size_t raw = std::min(kBlockSize, input.size() - offset);
        const auto* start = input.data() + offset;
        const size_t encoded = encode(start, raw, scratch.data(), raw);
        const bool compressed = encoded > 0 && encoded < raw;
        const size_t size = compressed ? encoded : raw;
        if (size > remaining - next.retained_) return false;
        const auto* data = compressed ? scratch.data() : start;
        Block block{{data, data + size}, raw, compressed};
        if (block.bytes.capacity() > remaining - next.retained_) return false;
        next.retained_ += block.bytes.capacity();
        next.blocks_.push_back(std::move(block));
        offset += raw;
      }
    } catch (const std::bad_alloc&) {
      return false;
    }
    *this = std::move(next);
    return true;
  }

  // Decoder must return the whole original block, or fail closed.
  template <typename Decoder>
  bool Unpack(std::vector<uint8_t>* output, Decoder decode) const {
    if (original_ == 0 || original_ > kMaxSheetBytes) return false;
    try {
      output->resize(original_);
    } catch (const std::bad_alloc&) {
      return false;
    }
    size_t offset = 0;
    for (const auto& block : blocks_) {
      if (block.original > original_ - offset) return false;
      if (block.compressed) {
        if (!decode(block.bytes.data(), block.bytes.size(),
                    output->data() + offset, block.original)) {
          return false;
        }
      } else {
        if (block.bytes.size() != block.original) return false;
        std::memcpy(output->data() + offset, block.bytes.data(), block.original);
      }
      offset += block.original;
    }
    return offset == original_;
  }

  size_t retained_bytes() const { return retained_; }

 private:
  struct Block {
    std::vector<uint8_t> bytes;
    size_t original;
    bool compressed;
  };
  std::vector<Block> blocks_;
  size_t original_ = 0;
  size_t retained_ = 0;
};

#endif
