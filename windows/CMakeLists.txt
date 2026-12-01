# OpenBF2.exe: the shared Qt front end (cmake/frontend.cmake) as a Windows application. The build tree's
# app\ folder is the application as it is shipped: OpenBF2.exe, the Qt DLLs and plugins (windeployqt),
# setup\ with the content manifests, licences\, and the client package x64\ when given.
set(app_dir "${CMAKE_BINARY_DIR}/app")
add_executable(OpenBF2 WIN32 ${frontend_application_sources} OpenBF2.rc OpenBF2.manifest)
target_link_libraries(OpenBF2 PRIVATE bf2_setup_frontend)
target_compile_definitions(OpenBF2 PRIVATE SETUP_UI_TEST_ROOT="${SETUP_SCRATCH}")
set_target_properties(OpenBF2 PROPERTIES RUNTIME_OUTPUT_DIRECTORY "${app_dir}" RUNTIME_OUTPUT_DIRECTORY_RELEASE "${app_dir}")
# The version resource (the top-level CMakeLists.txt): the file version is the setup's own, the product version the
# OpenBF2 release, numeric where Windows needs it
set_source_files_properties(OpenBF2.rc PROPERTIES COMPILE_DEFINITIONS
  "SETUP_FILE_VERSION_COMMAS=${PROJECT_VERSION_MAJOR},${PROJECT_VERSION_MINOR},${PROJECT_VERSION_PATCH},0;SETUP_FILE_VERSION=\"${PROJECT_VERSION}\";SETUP_PRODUCT_VERSION_COMMAS=${openbf2_release_major},${openbf2_release_minor},${openbf2_release_patch},0;SETUP_PRODUCT_VERSION=\"${openbf2_release}\"")

file(MAKE_DIRECTORY "${app_dir}/setup" "${app_dir}/licences")
file(COPY "${CMAKE_SOURCE_DIR}/core/content-150.tsv" "${CMAKE_SOURCE_DIR}/core/content-deluxe-150.tsv" "${CMAKE_SOURCE_DIR}/core/content-deluxe-base-150.tsv" "${CMAKE_SOURCE_DIR}/core/content-complete-150.tsv" DESTINATION "${app_dir}/setup")
configure_file("${CMAKE_SOURCE_DIR}/LICENSE" "${app_dir}/licences/OpenBF2-Setup-LICENSE.txt" COPYONLY)
configure_file("${CMAKE_SOURCE_DIR}/third_party/rtptool/LICENSE" "${app_dir}/licences/rtptool-LICENSE.txt" COPYONLY)
configure_file("${CMAKE_SOURCE_DIR}/third_party/THIRD-PARTY-NOTICES.txt" "${app_dir}/licences/Rust-dependencies.txt" COPYONLY)
configure_file("${CMAKE_SOURCE_DIR}/third_party/Qt-NOTICE.txt" "${app_dir}/licences/Qt-NOTICE.txt" COPYONLY)
configure_file("${CMAKE_SOURCE_DIR}/third_party/SDL3-LICENSE.txt" "${app_dir}/licences/SDL3-LICENSE.txt" COPYONLY)

# Qt's DLLs and plugins next to OpenBF2.exe, from the same Qt installation. The app downloads provider files over
# https (the tls plugin stays) but uses no Direct3D shader compilation and no network information
find_program(SETUP_WINDEPLOYQT windeployqt HINTS "${Qt6_DIR}/../../../bin" NO_DEFAULT_PATH REQUIRED)
add_custom_command(TARGET OpenBF2 POST_BUILD
  COMMAND "${SETUP_WINDEPLOYQT}" --release --no-translations --no-system-d3d-compiler --no-system-dxc-compiler --no-opengl-sw --no-compiler-runtime
    --skip-plugin-types networkinformation "$<TARGET_FILE:OpenBF2>"
  VERBATIM)

# The client package is supplied by the engine's build, never fetched here: the x64 one (BF2.exe with its DLLs and
# BF2OpenAL.dll). The folder is copied as it is. The 32-bit client is not shipped.
set(SETUP_CLIENT_X64 "" CACHE PATH "Folder with the x64 client package (BF2.exe and its DLLs)")
foreach(arch IN ITEMS x64)
  string(TOUPPER "${arch}" option)
  set(client "${SETUP_CLIENT_${option}}")
  if(client)
    # the files the launcher requires (windowsClientLayout in src/launch.cpp)
    foreach(file IN ITEMS BF2.exe dice_py.dll RendDX9.dll SwiffPlayer.dll BF2Audio.dll)
      if(NOT EXISTS "${client}/${file}")
        message(FATAL_ERROR "SETUP_CLIENT_${option}: ${file} is missing in ${client}")
      endif()
    endforeach()
    add_custom_target(bf2_setup_client_${arch} ALL
      COMMAND "${CMAKE_COMMAND}" -E rm -rf "${app_dir}/${arch}"
      COMMAND "${CMAKE_COMMAND}" -E copy_directory "${client}" "${app_dir}/${arch}"
      VERBATIM)
    add_dependencies(bf2_setup_client_${arch} OpenBF2)
  endif()
endforeach()

# The Visual C++ runtime beside OpenBF2.exe, app-local as in the client packages: a clean Windows has no
# MSVCP140.dll. The DLLs come from this compiler's redistributable folder (Microsoft's Distributable Code).
set(CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS_SKIP TRUE)
set(CMAKE_INSTALL_UCRT_LIBRARIES FALSE)
include(InstallRequiredSystemLibraries)
if(NOT CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS)
  message(FATAL_ERROR "The Visual C++ runtime DLLs of this compiler were not found")
endif()
add_custom_command(TARGET OpenBF2 POST_BUILD
  COMMAND "${CMAKE_COMMAND}" -E copy_if_different ${CMAKE_INSTALL_SYSTEM_RUNTIME_LIBS} "${app_dir}"
  VERBATIM)

# directx\: the cab of the 64-bit d3dx9_25.dll from Microsoft's DirectX June 2010 redist (ci/fetch-dependencies.sh),
# with the setup files its DIRECTX REDIST.TXT requires in any distribution of the runtime. The installer unpacks
# d3dx9_25.dll from the cab into x64\ (OpenBF2.iss); DXSETUP is never run. Each file is taken only with its known
# SHA-256. Microsoft's terms (third_party/DirectX-EULA.txt, the English text dsetup32.dll shows) are the installer's
# licence page and go into licences\.
set(SETUP_DIRECTX_REDIST "" CACHE PATH "Folder with DXSETUP's files from Microsoft's DirectX June 2010 redist")
if(SETUP_DIRECTX_REDIST)
  foreach(entry IN ITEMS
      "DXSETUP.exe=8f47d7121ef6532ad9ad9901e44e237f5c30448b752028c58a9d19521414e40d"
      "DSETUP.dll=2a61679eeedabf7d0d0ac14e5447486575622d6b7cfa56f136c1576ff96da21f"
      "dsetup32.dll=fb0e534f9b0926e518f1c2980640dfd29f14217cdfa37cf3a0c13349127ed9a8"
      "dxupdate.cab=e18a5404b612e88fa8b403c9b33f064c0a89528db7ef9a79aa116908d0e6afed"
      "dxdllreg_x86.cab=4afe0249a13868b7c4a92b4d53c998adf6053eb5e2c47fd81020fd8d4bb11150"
      "Apr2005_d3dx9_25_x64.cab=b4188ce988af9c4771ae0abcc7edc42a091133f9f20196564f51755dc55ea85d")
    string(REPLACE "=" ";" pair "${entry}")
    list(GET pair 0 file)
    list(GET pair 1 expected)
    file(SHA256 "${SETUP_DIRECTX_REDIST}/${file}" actual)
    if(NOT actual STREQUAL expected)
      message(FATAL_ERROR "SETUP_DIRECTX_REDIST: ${file} is not the file of the DirectX June 2010 redist")
    endif()
    configure_file("${SETUP_DIRECTX_REDIST}/${file}" "${app_dir}/directx/${file}" COPYONLY)
  endforeach()
  configure_file("${CMAKE_SOURCE_DIR}/third_party/DirectX-EULA.txt" "${app_dir}/licences/DirectX-EULA.txt" COPYONLY)
endif()

# The installer, openbf2-windows-setup.exe: Inno Setup (OpenBF2.iss) packs the app folder as it is
set(SETUP_ISCC "" CACHE FILEPATH "Inno Setup's ISCC.exe; with it, the installer target builds openbf2-windows-setup.exe")
# SETUP_SIGN: Inno signs the installer and its uninstaller with sign.cmd (sign.ps1 and its environment)
option(SETUP_SIGN "Sign the installer and the uninstaller (windows/sign.ps1)" OFF)
if(SETUP_ISCC)
  # the installer unpacks the 64-bit client's d3dx9_25.dll from directx\; without it the client cannot start
  if(NOT SETUP_DIRECTX_REDIST)
    message(FATAL_ERROR "SETUP_ISCC needs SETUP_DIRECTX_REDIST: the installer unpacks d3dx9_25.dll from its cab")
  endif()
  set(sign_options)
  if(SETUP_SIGN)
    file(TO_NATIVE_PATH "${CMAKE_CURRENT_SOURCE_DIR}/sign.cmd" sign_command)
    set(sign_options "/DSign" "/Sopenbf2=$q${sign_command}$q $f")
  endif()
  # a build folder reused from a release with both clients still has app\x86, which Inno would pack
  add_custom_target(installer
    COMMAND "${CMAKE_COMMAND}" -E rm -rf "${app_dir}/x86"
    COMMAND "${SETUP_ISCC}" /Q "/DAppVersion=${openbf2_release}" "/DVersionInfo=${openbf2_release_number}" "/DSourceDir=${app_dir}"
      "/DOutputDir=${CMAKE_BINARY_DIR}/installer" "/DOutputBaseFilename=openbf2-windows-setup" ${sign_options}
      "${CMAKE_CURRENT_SOURCE_DIR}/OpenBF2.iss"
    VERBATIM)
  add_dependencies(installer OpenBF2)
  foreach(arch IN ITEMS x64)
    if(TARGET bf2_setup_client_${arch})
      add_dependencies(installer bf2_setup_client_${arch})
    endif()
  endforeach()
endif()
