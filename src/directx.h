// The 64-bit DirectX 9 runtime of the Windows x64 client: d3dx9_25.dll of April 2005, Microsoft's 64-bit build (the
// game folder's copy is 32-bit). Windows does not ship it. The installer (windows/OpenBF2.iss) unpacks it from
// Microsoft's Apr2005_d3dx9_25_x64.cab in directx\ into x64\, without administrator rights.
#pragma once

#include <filesystem>

namespace setup {
#if defined(_WIN32)
	// whether the client in `folder` finds a 64-bit d3dx9_25.dll: its own copy, or the system's (System32 of this
	// 64-bit process)
	bool d3dxPresent(const std::filesystem::path& folder);
#endif
}
