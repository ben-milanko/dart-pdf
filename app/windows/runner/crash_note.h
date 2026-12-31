#ifndef RUNNER_CRASH_NOTE_H_
#define RUNNER_CRASH_NOTE_H_

#include <string>
#include <vector>

namespace crash_note {
std::string SystemLines();
bool Install(const std::wstring& path, const std::string& header);

// Only EventData positions 1, 2, 4, 7 and 8 cross this boundary.
std::vector<std::wstring> FindEvent(long long since_ms, long long until_ms);
}  // namespace crash_note
#endif
