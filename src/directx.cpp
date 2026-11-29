#include "directx.h"

#if defined(_WIN32)
#ifndef NOMINMAX
#define NOMINMAX
#endif
#ifndef WIN32_LEAN_AND_MEAN
#define WIN32_LEAN_AND_MEAN
#endif
#include <windows.h>

namespace fs = std::filesystem;

bool setup::d3dxPresent(const fs::path& folder)
{
	std::error_code error;
	if (fs::is_regular_file(folder / "d3dx9_25.dll", error))
		return true;
	wchar_t system[MAX_PATH]{};
	auto length = GetSystemDirectoryW(system, MAX_PATH);
	return length > 0 && length < MAX_PATH && fs::is_regular_file(fs::path{ system } / "d3dx9_25.dll", error);
}
#endif
