#pragma once
#include <string>
#include <string_view>

namespace setup {
// Products are independent of disc editions: Deluxe requires both products.
// A Steam Complete Collection key is valid for both.
enum class KeyEdition { BF2, SpecialForces };
// Local retail checksum only; no activation or ownership verdict. Accepts ASCII
// case-insensitive compact keys or five groups separated by single hyphens.
// No trimming, logging, I/O, mutable global state, or key reconstruction.
bool validateKey(KeyEdition edition, std::string_view key);
// A Steam Complete Collection key: the one key covers both products.
bool completeCollectionKey(std::string_view key);
// Shape only: twenty letters or digits, compact or in five hyphenated groups.
bool keyFormat(const std::string& key);
}
