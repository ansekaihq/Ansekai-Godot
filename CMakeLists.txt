cmake_minimum_required(VERSION 3.24)

# The Godot plugin of Ansekai: a GDExtension on the native SDK, which is built into it so every platform has one file
project(ansekai_godot LANGUAGES C CXX)

include(FetchContent)

# godot-cpp picks the C runtime of Visual Studio, the parts that ask for an old CMake (Mbed TLS) take the same one
set(CMAKE_POLICY_DEFAULT_CMP0091 NEW)

# 4.5 is the newest API godot-cpp has a release of, an extension built on it runs in 4.5 and every Godot after it
# Named by its commit, a tag can move; a commit needs the whole history, a shallow clone only finds tags and branches
FetchContent_Declare(
    godot_cpp
    GIT_REPOSITORY https://github.com/godotengine/godot-cpp
    GIT_TAG e83fd0904c13356ed1d4c3d09f8bb9132bdc6b77 # godot-4.5-stable
)
# Its headers are not ours, our warnings stay on our code
set(GODOTCPP_SYSTEM_HEADERS ON CACHE BOOL "" FORCE)
FetchContent_MakeAvailable(godot_cpp)

# The native SDK as a static part of this library, without its programs for tests
# It lives in Ansekai-Native: a checkout of this one inside Ansekai/SDKs finds it next door, ANSEKAI_NATIVE_DIR names another one,
# and a checkout alone takes it from GitHub at ANSEKAI_NATIVE_REF
set(ANSEKAI_SHARED OFF CACHE BOOL "" FORCE)
set(ANSEKAI_EXAMPLES OFF CACHE BOOL "" FORCE)
set(ANSEKAI_NATIVE_DIR "" CACHE PATH "A checkout of Ansekai-Native")
set(ANSEKAI_NATIVE_REF "406ac614d5bcbc894730eca39931ae5c6d5728f1" CACHE STRING "The commit of Ansekai-Native to take the native SDK from") # After v1.4.0

if(ANSEKAI_NATIVE_DIR STREQUAL "" AND EXISTS "${CMAKE_CURRENT_SOURCE_DIR}/../native/CMakeLists.txt")
    set(ANSEKAI_NATIVE_DIR "${CMAKE_CURRENT_SOURCE_DIR}/../native")
endif()

if(ANSEKAI_NATIVE_DIR STREQUAL "")
    FetchContent_Declare(
        ansekai
        GIT_REPOSITORY https://github.com/ansekaihq/Ansekai-Native
        GIT_TAG ${ANSEKAI_NATIVE_REF}
    )
    FetchContent_MakeAvailable(ansekai)
else()
    add_subdirectory(${ANSEKAI_NATIVE_DIR} native)
endif()

add_library(ansekai_godot SHARED
    src/register_types.cpp
    src/client.cpp
    src/request.cpp
    src/room.cpp
    src/subscription.cpp
    src/timeline.cpp
    src/wire.cpp
)
target_include_directories(ansekai_godot PRIVATE src)
target_link_libraries(ansekai_godot PRIVATE godot-cpp ansekai)

get_target_property(ANSEKAI_GODOT_SUFFIX godot-cpp GODOTCPP_SUFFIX)

# The demo project carries the plugin, a build puts its library there
set(ANSEKAI_GODOT_OUT "${CMAKE_CURRENT_SOURCE_DIR}/demo/addons/ansekai/bin")

set_target_properties(ansekai_godot PROPERTIES
    CXX_STANDARD 17
    CXX_EXTENSIONS OFF
    CXX_VISIBILITY_PRESET hidden
    POSITION_INDEPENDENT_CODE ON
    PREFIX "lib"
    OUTPUT_NAME "ansekai${ANSEKAI_GODOT_SUFFIX}"
    LIBRARY_OUTPUT_DIRECTORY "$<1:${ANSEKAI_GODOT_OUT}>"
    RUNTIME_OUTPUT_DIRECTORY "$<1:${ANSEKAI_GODOT_OUT}>"
)

# Only the entry Godot calls leaves the library, Godot has its own Mbed TLS and the one inside must not meet it
if(APPLE)
    # A Mac loads a framework or a plain dylib, Godot finds this one by the name in ansekai.gdextension
    set_target_properties(ansekai_godot PROPERTIES SUFFIX ".dylib")
    target_link_options(ansekai_godot PRIVATE "LINKER:-exported_symbols_list,${CMAKE_CURRENT_SOURCE_DIR}/src/exports.txt")
elseif(NOT WIN32)
    target_link_options(ansekai_godot PRIVATE "LINKER:--version-script=${CMAKE_CURRENT_SOURCE_DIR}/src/exports.map")
endif()

if(CMAKE_CXX_COMPILER_ID MATCHES "GNU|Clang")
    target_compile_options(ansekai_godot PRIVATE -Wall -Wextra)
endif()
