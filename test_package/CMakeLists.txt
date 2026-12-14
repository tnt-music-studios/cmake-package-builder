cmake_minimum_required(VERSION 3.24)
project(
    PackageBuilderTest
    VERSION 1.0.0
    DESCRIPTION "PackageBuilder test package"
    LANGUAGES CXX)

# Verify the package can be found and included
find_package(PackageBuilder REQUIRED CONFIG)
include(PackageBuilder)
find_package(ZLIB REQUIRED CONFIG)

message(STATUS "PackageBuilder module was successfully found and included.")

# Another package's project, configured first in the same build tree.
add_subdirectory(other_package)

# A three-executable sample whose component list leaves the game out, so the package carries the
# GUI app and the command-line tool, beside the package's Start Menu links. The app is the
# PRIMARY_TARGET, so it names the package and gets the desktop shortcut. The tool has no .desktop
# file, which is no reason to warn on Linux, and on Windows it is a console executable, so it gets
# no Start Menu entry or desktop shortcut, but puts the bin directory on PATH. conanfile.py checks
# that the configure warns about neither, that the archive holds the app, the tool and the MSVC C++
# runtime and not the game, that the app's and tool's runtime dependencies install in Runtime while
# the game's stay in Game, and on Windows that the one-click installer compiles and writes the
# install directory into the uninstall entry. The full sample also opts in to third-party notices:
# conanfile.py checks that its archive's bin/THIRD-PARTY-NOTICES.txt holds the licences of exactly
# the work the three executables link, a real Conan package's included, that the copy in the build
# tree's root is the only one there, and that the other package carries none. conanfile.py also
# configures the bare sample once: a package of the GUI app alone whose package_create() passes no
# argument, so it names no publisher and no Start Menu links, infers the app as its PRIMARY_TARGET,
# and inherits nothing of the other package's (other_package/CMakeLists.txt). Between the two, it
# configures the full sample once per link the notices must refuse, and checks that each fails.
option(PACKAGE_BUILDER_TEST_BARE "Package the GUI app alone, passing package_create() no argument"
       OFF)
set(PACKAGE_BUILDER_TEST_FAILURE
    ""
    CACHE STRING "The notices failure to provoke: UNLICENSED, INVISIBLE, UNREADABLE or PROPERTY")
if(PACKAGE_BUILDER_TEST_BARE)
    set(_test_vendor "")
    set(_test_components Runtime)
    set(_test_menu_links "")
    package_create()
else()
    set(_test_vendor "Test Vendor")
    set(_test_components Runtime Tool)
    set(_test_menu_links "bin/guide.html" "Test Guide" "https://example.com/tool"
                         "Test Tool Website")
    package_create(
        VENDOR
        "${_test_vendor}"
        PRIMARY_TARGET
        test_app
        MENU_LINKS
        ${_test_menu_links}
        THIRD_PARTY_NOTICES)
endif()

file(WRITE "${CMAKE_CURRENT_BINARY_DIR}/test-game.desktop"
     "[Desktop Entry]\nType=Application\nName=Test game\nExec=test-game\n")
package_add_executable(
    test_game
    main.cpp
    DISPLAY_NAME
    "Test Game"
    COMPONENT
    Game
    LINUX_DESKTOP_FILE
    "${CMAKE_CURRENT_BINARY_DIR}/test-game.desktop")
package_add_executable(test_tool main.cpp DISPLAY_NAME "Test Tool" COMPONENT Tool)
set_target_properties(test_game PROPERTIES OUTPUT_NAME test-game)
set_target_properties(test_tool PROPERTIES OUTPUT_NAME test-tool)
package_add_executable(test_app WIN32 main.cpp DISPLAY_NAME "Test App")
set_target_properties(test_app PROPERTIES OUTPUT_NAME test-app)
# The GUI subsystem defaults to a WinMain entry; keep the shared plain main() under MSVC.
target_link_options(test_app PRIVATE $<$<CXX_COMPILER_ID:MSVC>:/ENTRY:mainCRTStartup>)

# What the notices must and must not carry. The app links a real Conan package. The tool reaches
# registered work through a static library, and the work is registered through its alias. The game
# ships in no package and its work is listed all the same, since one file covers every runtime
# target. Work no runtime target links stays out.
target_link_libraries(test_app PRIVATE ZLIB::ZLIB)
foreach(work IN ITEMS vendored game unlinked)
    add_library(test_${work}_work INTERFACE)
endforeach()
add_library(test::vendored_work ALIAS test_vendored_work)
add_library(test_vendored_library STATIC vendored/vendored.cpp)
target_link_libraries(test_vendored_library PRIVATE test::vendored_work)
package_register_third_party_license(test::vendored_work "Vendored Work" vendored/LICENSE.txt)
package_register_third_party_license(test_game_work "Game Work" game/LICENSE.txt)
package_register_third_party_license(test_unlinked_work "Unlinked Work" unlinked/LICENSE.txt)
target_link_libraries(test_tool PRIVATE test_vendored_library)
target_link_libraries(test_game PRIVATE test_game_work)

# The links that must fail the configure, one provoked per run: a Conan package that ships code
# and no licence, a namespaced target the root cannot see, and two links no walk can read, a
# condition that nests another and a target property's value.
if(PACKAGE_BUILDER_TEST_FAILURE STREQUAL "UNLICENSED")
    add_library(Unlicensed::unlicensed INTERFACE IMPORTED)
    target_include_directories(Unlicensed::unlicensed
                               INTERFACE "${CMAKE_CURRENT_SOURCE_DIR}/unlicensed_package/include")
    target_link_libraries(test_tool PRIVATE Unlicensed::unlicensed)
elseif(PACKAGE_BUILDER_TEST_FAILURE STREQUAL "INVISIBLE")
    add_subdirectory(invisible)
    target_link_libraries(test_tool PRIVATE test_invisible_user)
elseif(PACKAGE_BUILDER_TEST_FAILURE STREQUAL "UNREADABLE")
    target_link_libraries(test_tool PRIVATE "$<$<NOT:$<CONFIG:Nothing>>:test_game_work>")
elseif(PACKAGE_BUILDER_TEST_FAILURE STREQUAL "PROPERTY")
    target_link_libraries(test_tool PRIVATE "$<TARGET_PROPERTY:PACKAGE_BUILDER_TEST_LINKS>")
endif()

set(PACKAGE_BUILDER_CPACK_COMPONENTS ${_test_components})
package_install()

function(_test_expect what actual expected)
    if(NOT "${actual}" STREQUAL "${expected}")
        message(FATAL_ERROR "${what}: expected '${expected}', got '${actual}'")
    endif()
endfunction()

get_target_property(_game_component test_game PACKAGE_BUILDER_COMPONENT)
_test_expect("game component" "${_game_component}" "Game")
get_target_property(_tool_component test_tool PACKAGE_BUILDER_COMPONENT)
_test_expect("tool component" "${_tool_component}" "Tool")

# Reads the generated CPack configuration in a scope of its own and checks the package it describes.
function(_test_package_configuration)
    include("${CMAKE_BINARY_DIR}/CPackConfig.cmake")
    _test_expect("components" "${CPACK_COMPONENTS_ALL}" "${_test_components}")
    _test_expect("Runtime required" "${CPACK_COMPONENT_RUNTIME_REQUIRED}" "TRUE")
    _test_expect("file name" "${CPACK_PACKAGE_FILE_NAME}"
                 "PackageBuilderTest-1.0.0-${CPACK_SYSTEM_NAME}")
    # Defined even when empty: an undefined vendor would take CPack's default, "Humanity".
    if(NOT DEFINED CPACK_PACKAGE_VENDOR)
        message(FATAL_ERROR "CPACK_PACKAGE_VENDOR is undefined, so CPack names a default vendor")
    endif()
    _test_expect("vendor" "${CPACK_PACKAGE_VENDOR}" "${_test_vendor}")
    if(WIN32)
        if(_test_vendor)
            _test_expect("install directory" "${CPACK_PACKAGE_INSTALL_DIRECTORY}"
                         "Test Vendor\\Test App")
        else()
            _test_expect("install directory" "${CPACK_PACKAGE_INSTALL_DIRECTORY}" "Test App")
        endif()
        _test_expect("registry key" "${CPACK_PACKAGE_INSTALL_REGISTRY_KEY}" "Test App")

        # Neither the package nor the app names an icon, so the installer carries none of its own.
        _test_expect("installer icon" "${CPACK_NSIS_MUI_ICON}" "")

        # Only the GUI app gets a Start Menu entry: the console tool gets none, and nothing of the
        # unlisted game's appears. The package's links join the app's entry.
        _test_expect("executables" "${CPACK_PACKAGE_EXECUTABLES}" "test-app;Test App")
        _test_expect("menu links" "${CPACK_NSIS_MENU_LINKS}" "${_test_menu_links}")

        # The uninstaller removes the vendor folder it created once it is empty, and with no vendor
        # never touches the install directory's parent.
        string(FIND "${CPACK_NSIS_DELETE_ICONS_EXTRA}" "RMDir \"$INSTDIR\\..\"" _found)
        if(_test_vendor AND _found EQUAL -1)
            message(FATAL_ERROR "the uninstaller keeps the vendor folder:\n"
                                "${CPACK_NSIS_DELETE_ICONS_EXTRA}")
        elseif(NOT _test_vendor AND NOT _found EQUAL -1)
            message(FATAL_ERROR "the uninstaller removes the parent of a vendor-less install:\n"
                                "${CPACK_NSIS_DELETE_ICONS_EXTRA}")
        endif()

        # The primary GUI app gets the desktop shortcut; neither the tool nor the game gets one.
        set(_shortcuts "${CPACK_NSIS_CREATE_ICONS_EXTRA}")
        string(FIND "${_shortcuts}" "$DESKTOP\\Test App.lnk" _found)
        if(_found EQUAL -1)
            message(FATAL_ERROR "the app has no desktop shortcut:\n${_shortcuts}")
        endif()
        string(TOLOWER "${_shortcuts}" _shortcuts_lower)
        if(_shortcuts_lower MATCHES "test tool|game")
            message(FATAL_ERROR "shortcuts name the tool or the unlisted game:\n${_shortcuts}")
        endif()

        # The packaged tool puts the bin directory on PATH, through the plugin the installed
        # PackageBuilder carries; the GUI app alone leaves PATH alone.
        if("Tool" IN_LIST _test_components)
            _test_expect("PATH modification" "${CPACK_NSIS_MODIFY_PATH}" "ON")
        else()
            _test_expect("PATH modification" "${CPACK_NSIS_MODIFY_PATH}" "OFF")
        endif()
        _test_expect("bin directory" "${CPACK_PACKAGE_BUILDER_NSIS_BINDIR}" "bin")
        if(NOT EXISTS "${CPACK_PACKAGE_BUILDER_NSIS_PLUGIN_DIR}/x86-unicode/EnVar.dll")
            message(FATAL_ERROR "the one-click template's EnVar plugin is missing from "
                                "${CPACK_PACKAGE_BUILDER_NSIS_PLUGIN_DIR}")
        endif()
    endif()
endfunction()
_test_package_configuration()

message(STATUS "PackageBuilder produced the expected package configuration.")
