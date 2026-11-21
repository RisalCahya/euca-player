# Project-level configuration.
cmake_minimum_required(VERSION 3.14)
project(euca_player LANGUAGES CXX)

# The name of the executable created for the application. Change this to change
# the on-disk name of your application.
set(BINARY_NAME "euca_player")

# Explicitly opt in to modern CMake behaviors to avoid warnings with recent
# versions of CMake.
cmake_policy(VERSION 3.14...3.25)

# Define build configuration option.
get_property(IS_MULTICONFIG GLOBAL PROPERTY GENERATOR_IS_MULTI_CONFIG)
if(IS_MULTICONFIG)
  set(CMAKE_CONFIGURATION_TYPES "Debug;Profile;Release"
    CACHE STRING "" FORCE)
else()
  if(NOT CMAKE_BUILD_TYPE AND NOT CMAKE_CONFIGURATION_TYPES)
    set(CMAKE_BUILD_TYPE "Debug" CACHE
      STRING "Flutter build mode" FORCE)
    set_property(CACHE CMAKE_BUILD_TYPE PROPERTY STRINGS
      "Debug" "Profile" "Release")
  endif()
endif()
# Define settings for the Profile build mode.
set(CMAKE_EXE_LINKER_FLAGS_PROFILE "${CMAKE_EXE_LINKER_FLAGS_RELEASE}")
set(CMAKE_SHARED_LINKER_FLAGS_PROFILE "${CMAKE_SHARED_LINKER_FLAGS_RELEASE}")
set(CMAKE_C_FLAGS_PROFILE "${CMAKE_C_FLAGS_RELEASE}")
set(CMAKE_CXX_FLAGS_PROFILE "${CMAKE_CXX_FLAGS_RELEASE}")

# Use Unicode for all projects.
add_definitions(-DUNICODE -D_UNICODE)

# Compilation settings that should be applied to most targets.
#
# Be cautious about adding new options here, as plugins use this function by
# default. In most cases, you should add new options to specific targets instead
# of modifying this function.
function(APPLY_STANDARD_SETTINGS TARGET)
  target_compile_features(${TARGET} PUBLIC cxx_std_17)
  target_compile_options(${TARGET} PRIVATE /W4 /WX /wd"4100")
  target_compile_options(${TARGET} PRIVATE /EHsc)
  target_compile_definitions(${TARGET} PRIVATE "_HAS_EXCEPTIONS=0")
  target_compile_definitions(${TARGET} PRIVATE "$<$<CONFIG:Debug>:_DEBUG>")
endfunction()

# Flutter library and tool build rules.
set(FLUTTER_MANAGED_DIR "${CMAKE_CURRENT_SOURCE_DIR}/flutter")
add_subdirectory(${FLUTTER_MANAGED_DIR})

# Application build; see runner/CMakeLists.txt.
add_subdirectory("runner")


# Generated plugin build rules, which manage building the plugins and adding
# them to the application.
set(EUCA_AUDIOTAGS_WINDOWS_DIR
  "${FLUTTER_MANAGED_DIR}/ephemeral/.plugin_symlinks/audiotags/windows")
if(EXISTS "${EUCA_AUDIOTAGS_WINDOWS_DIR}/CMakeLists.txt")
  get_filename_component(
    EUCA_AUDIOTAGS_WINDOWS_REAL_DIR
    "${EUCA_AUDIOTAGS_WINDOWS_DIR}"
    REALPATH
  )

  # audiotags extracts its bundled DLL in its source directory. CMake refuses
  # to extract an archive through Flutter's plugin symlink, so extract through
  # the resolved pub-cache path before adding the plugin subdirectory.
  if(NOT EXISTS "${EUCA_AUDIOTAGS_WINDOWS_REAL_DIR}/audiotags.dll")
    set(EUCA_AUDIOTAGS_ARCHIVE
      "${EUCA_AUDIOTAGS_WINDOWS_REAL_DIR}/windows.tar.gz")
    if(NOT EXISTS "${EUCA_AUDIOTAGS_ARCHIVE}")
      file(STRINGS
        "${EUCA_AUDIOTAGS_WINDOWS_REAL_DIR}/../pubspec.yaml"
        EUCA_AUDIOTAGS_VERSION_LINE
        REGEX "^version:"
      )
      string(REGEX REPLACE
        "^version:[ \t]*"
        ""
        EUCA_AUDIOTAGS_VERSION
        "${EUCA_AUDIOTAGS_VERSION_LINE}"
      )
      if(NOT EUCA_AUDIOTAGS_VERSION)
        message(FATAL_ERROR "Could not determine the audiotags package version.")
      endif()

      file(DOWNLOAD
        "https://github.com/erikas-taroza/audiotags/releases/download/v${EUCA_AUDIOTAGS_VERSION}/windows.tar.gz"
        "${EUCA_AUDIOTAGS_ARCHIVE}"
        TLS_VERIFY ON
        STATUS EUCA_AUDIOTAGS_DOWNLOAD_STATUS
      )
      list(GET EUCA_AUDIOTAGS_DOWNLOAD_STATUS 0 EUCA_AUDIOTAGS_DOWNLOAD_CODE)
      if(NOT EUCA_AUDIOTAGS_DOWNLOAD_CODE EQUAL 0)
        list(GET EUCA_AUDIOTAGS_DOWNLOAD_STATUS 1 EUCA_AUDIOTAGS_DOWNLOAD_ERROR)
        message(FATAL_ERROR
          "Could not download the audiotags Windows archive: ${EUCA_AUDIOTAGS_DOWNLOAD_ERROR}")
      endif()
    endif()

    execute_process(
      COMMAND "${CMAKE_COMMAND}" -E tar -xzf windows.tar.gz
      WORKING_DIRECTORY "${EUCA_AUDIOTAGS_WINDOWS_REAL_DIR}"
      RESULT_VARIABLE EUCA_AUDIOTAGS_EXTRACT_RESULT
      ERROR_VARIABLE EUCA_AUDIOTAGS_EXTRACT_ERROR
    )
    if(NOT EUCA_AUDIOTAGS_EXTRACT_RESULT EQUAL 0)
      message(FATAL_ERROR
        "Could not extract the audiotags Windows archive: ${EUCA_AUDIOTAGS_EXTRACT_ERROR}")
    endif()
  endif()
endif()

include(flutter/generated_plugins.cmake)

# MSVC 14.52 deprecates the coroutine support used by this plugin's WinRT
# headers. Keep the compatibility suppression scoped to its target.
if(TARGET just_audio_windows_plugin)
  target_compile_definitions(just_audio_windows_plugin PRIVATE
    "_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS")
endif()


# === Installation ===
# Support files are copied into place next to the executable, so that it can
# run in place. This is done instead of making a separate bundle (as on Linux)
# so that building and running from within Visual Studio will work.
set(BUILD_BUNDLE_DIR "$<TARGET_FILE_DIR:${BINARY_NAME}>")
# Make the "install" step default, as it's required to run.
set(CMAKE_VS_INCLUDE_INSTALL_TO_DEFAULT_BUILD 1)
if(CMAKE_INSTALL_PREFIX_INITIALIZED_TO_DEFAULT)
  set(CMAKE_INSTALL_PREFIX "${BUILD_BUNDLE_DIR}" CACHE PATH "..." FORCE)
endif()

set(INSTALL_BUNDLE_DATA_DIR "${CMAKE_INSTALL_PREFIX}/data")
set(INSTALL_BUNDLE_LIB_DIR "${CMAKE_INSTALL_PREFIX}")

install(TARGETS ${BINARY_NAME} RUNTIME DESTINATION "${CMAKE_INSTALL_PREFIX}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_ICU_DATA_FILE}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  COMPONENT Runtime)

install(FILES "${FLUTTER_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
  COMPONENT Runtime)

if(PLUGIN_BUNDLED_LIBRARIES)
  install(FILES "${PLUGIN_BUNDLED_LIBRARIES}"
    DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
    COMPONENT Runtime)
endif()

# Copy the native assets provided by the build.dart from all packages.
set(NATIVE_ASSETS_DIR "${PROJECT_BUILD_DIR}native_assets/windows/")
install(DIRECTORY "${NATIVE_ASSETS_DIR}"
   DESTINATION "${INSTALL_BUNDLE_LIB_DIR}"
   COMPONENT Runtime)

# Fully re-copy the assets directory on each build to avoid having stale files
# from a previous install.
set(FLUTTER_ASSET_DIR_NAME "flutter_assets")
install(CODE "
  file(REMOVE_RECURSE \"${INSTALL_BUNDLE_DATA_DIR}/${FLUTTER_ASSET_DIR_NAME}\")
  " COMPONENT Runtime)
install(DIRECTORY "${PROJECT_BUILD_DIR}/${FLUTTER_ASSET_DIR_NAME}"
  DESTINATION "${INSTALL_BUNDLE_DATA_DIR}" COMPONENT Runtime)

# Install the AOT library on non-Debug builds only.
install(FILES "${AOT_LIBRARY}" DESTINATION "${INSTALL_BUNDLE_DATA_DIR}"
  CONFIGURATIONS Profile;Release
  COMPONENT Runtime)
