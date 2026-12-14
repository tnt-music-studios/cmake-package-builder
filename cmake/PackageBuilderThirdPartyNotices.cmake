include_guard(GLOBAL)

# PackageBuilderThirdPartyNotices.cmake
#
# THIRD-PARTY-NOTICES.txt, for a package whose package_create() passes THIRD_PARTY_NOTICES: the
# licence of every piece of third-party work the package's runtime targets link. What it holds is
# read off their link graph and never written down, so a new dependency's licence reaches it by
# itself:
#
# - A Conan package: a linked imported target whose headers or library lie in a Conan package
#   folder brings each distinct licence text under licenses/ in that folder once. A linked imported
#   target that lies in none is a system library, which the package does not ship.
# - Anything else, such as vendored sources or art embedded as binary data: the licences
#   package_register_third_party_license() registers on the target that compiles it in.
#
# Configure fails on linked work whose licence it cannot find, so the file is never silently short.

# Sets <out_var> to <item> without the generator expressions that wrap it in a link list: the
# wrappers that pass their item through, `$<LINK_ONLY:x>`, `$<COMPILE_ONLY:x>`,
# `$<BUILD_INTERFACE:x>`, `$<BUILD_LOCAL_INTERFACE:x>` and `$<INSTALL_INTERFACE:x>`; the CMakeDeps
# form `$<$<CONFIG:Debug>:x;y>`, which a list splits into `$<$<CONFIG:Debug>:x` and `y>`; and a link
# feature, `$<LINK_LIBRARY:f,x,y>` or `$<LINK_GROUP:f,x,y>`, whose items it leaves comma-separated.
# Any other expression, such as `$<TARGET_PROPERTY:p>` or a condition that nests another, keeps its
# `$<`.
function(_package_unwrapped_item item out_var)
    set(pass_through
        "LINK_ONLY|COMPILE_ONLY|BUILD_INTERFACE|BUILD_LOCAL_INTERFACE|INSTALL_INTERFACE")
    string(REGEX REPLACE "^(\\$<(\\$<[^>]*>:|LINK_(LIBRARY|GROUP):[^,>]+,|(${pass_through}):))+" ""
                         item "${item}")
    string(REGEX REPLACE ">+$" "" item "${item}")
    set(${out_var}
        "${item}"
        PARENT_SCOPE)
endfunction()

# Sets <out_var> to the nearest folder at or above <path> that holds <marker>, or to "" when none
# does.
function(_package_nearest_folder_holding path marker out_var)
    set(folder "${path}")
    while(NOT folder STREQUAL "")
        if(EXISTS "${folder}/${marker}")
            set(${out_var}
                "${folder}"
                PARENT_SCOPE)
            return()
        endif()
        cmake_path(GET folder PARENT_PATH parent)
        if(parent STREQUAL folder)
            break()
        endif()
        set(folder "${parent}")
    endwhile()
    set(${out_var}
        ""
        PARENT_SCOPE)
endfunction()

# Sets <out_var> to the Conan package folder the imported target <target> lies in, or to "" when it
# lies in none, which makes it a system library. Every Conan package holds conaninfo.txt at its
# root (its package id is that file's hash), so the package is the nearest folder holding one above
# the target's own headers or library. A package's licences do not vary with its build type, so in
# a tree that holds several configurations of a package the first one found speaks for it.
function(_package_conan_package_of target out_var)
    # The configurations the target lists, and those this build can select: classic CMakeDeps sets
    # IMPORTED_LOCATION_<CONFIG> without listing <CONFIG> in IMPORTED_CONFIGURATIONS.
    get_property(
        configurations
        TARGET ${target}
        PROPERTY IMPORTED_CONFIGURATIONS)
    list(APPEND configurations ${CMAKE_CONFIGURATION_TYPES} ${CMAKE_BUILD_TYPE})
    list(TRANSFORM configurations TOUPPER)
    list(TRANSFORM configurations PREPEND IMPORTED_LOCATION_ OUTPUT_VARIABLE config_locations)

    set(package "")
    foreach(property IN ITEMS INTERFACE_INCLUDE_DIRECTORIES IMPORTED_LOCATION ${config_locations})
        get_property(
            paths
            TARGET ${target}
            PROPERTY ${property})
        foreach(path IN LISTS paths)
            _package_unwrapped_item("${path}" path)
            if(package STREQUAL "" AND IS_ABSOLUTE "${path}")
                _package_nearest_folder_holding("${path}" conaninfo.txt package)
            endif()
        endforeach()
    endforeach()
    set(${out_var}
        "${package}"
        PARENT_SCOPE)
endfunction()

# Appends to the list <entries_var> one "<section>|<licence file>" entry for each distinct licence
# text the Conan package in <package>, named <name>, ships under licenses/. A package built from
# several libraries files each one's licence in a subfolder of licenses/ (bgfx's bgfx/, bimg/, bx/),
# and a package may file one text more than once (SDL3's LICENSE.txt and SDL3/LICENSE.txt), so the
# files are grouped by content and each text gets one section: "<name>" when a copy sits at the root
# of licenses/, which makes it the package's own, and otherwise "<name> (<folder>, ...)", naming
# every folder that files it. Configure fails on a package that ships no licence. A package that
# holds nothing but Conan's own metadata ships no code, as the stand-ins for system libraries do
# (opengl/system), so it needs no notice.
function(_package_append_conan_licenses entries_var name package)
    file(
        GLOB package_contents
        RELATIVE "${package}"
        "${package}/*")
    list(REMOVE_ITEM package_contents conaninfo.txt conanmanifest.txt)
    if(NOT package_contents)
        return()
    endif()

    file(
        GLOB_RECURSE package_licences
        RELATIVE "${package}/licenses"
        "${package}/licenses/*")
    if(NOT package_licences)
        message(
            FATAL_ERROR
                "The Conan package ${name} ships no licence under ${package}/licenses, "
                "so THIRD-PARTY-NOTICES.txt cannot carry its notice. Its recipe must "
                "package one.")
    endif()
    set(hashes "")
    foreach(licence IN LISTS package_licences)
        file(SHA256 "${package}/licenses/${licence}" hash)
        list(APPEND hashes "${hash}")
    endforeach()
    set(texts ${hashes})
    list(REMOVE_DUPLICATES texts)

    # For each text, the first copy at the root of licenses/ and, failing one, the first copy in a
    # folder, with every folder that files it; the glob lists the files in a stable sorted order.
    foreach(text IN LISTS texts)
        set(own_copy "")
        set(folder_copy "")
        set(folders "")
        foreach(licence hash IN ZIP_LISTS package_licences hashes)
            if(NOT hash STREQUAL text)
                continue()
            endif()
            cmake_path(GET licence PARENT_PATH folder)
            if(folder STREQUAL "")
                if(own_copy STREQUAL "")
                    set(own_copy "${licence}")
                endif()
            else()
                if(folder_copy STREQUAL "")
                    set(folder_copy "${licence}")
                endif()
                list(APPEND folders "${folder}")
            endif()
        endforeach()
        if(NOT own_copy STREQUAL "")
            list(APPEND ${entries_var} "${name}|${package}/licenses/${own_copy}")
        else()
            list(REMOVE_DUPLICATES folders)
            list(JOIN folders ", " folder_names)
            list(APPEND ${entries_var}
                 "${name} (${folder_names})|${package}/licenses/${folder_copy}")
        endif()
    endforeach()
    set(${entries_var}
        ${${entries_var}}
        PARENT_SCOPE)
endfunction()

# Collects into <out_var> the <seed>... and every target they link, read from the link graph as
# CMake itself resolves it: the seeds' own links, then each reached target's links and usage
# requirements. A link a generator-expression condition guards counts as linked, so the walk errs
# towards a notice too many, never one too few. An expression the walk cannot read fails configure
# for the same reason. A name holding "::" is always a target, so one not visible here fails
# configure instead of dropping out of the notices: an imported target is visible only at and
# below the directory that found its package, unless it was found GLOBAL.
#
# _package_linked_targets(<out_var> <seed>...)
function(_package_linked_targets out_var)
    set(seeds ${ARGN})
    set(pending ${seeds})
    set(linked "")
    while(pending)
        list(POP_FRONT pending target)
        get_property(
            aliased
            TARGET ${target}
            PROPERTY ALIASED_TARGET)
        if(aliased)
            set(target ${aliased})
        endif()
        if(target IN_LIST linked)
            continue()
        endif()
        list(APPEND linked ${target})

        get_property(
            own_links
            TARGET ${target}
            PROPERTY LINK_LIBRARIES)
        get_property(
            usage_links
            TARGET ${target}
            PROPERTY INTERFACE_LINK_LIBRARIES)
        foreach(link IN LISTS own_links usage_links)
            _package_unwrapped_item("${link}" link)
            if(link MATCHES "[$]<")
                message(
                    FATAL_ERROR
                        "${target} links ${link} through a generator expression "
                        "THIRD-PARTY-NOTICES.txt cannot read, so a licence could go missing. "
                        "State the link under a single condition.")
            endif()
            # A link feature leaves its items comma-separated; a target's name holds no comma.
            string(REPLACE "," ";" link_items "${link}")
            foreach(item IN LISTS link_items)
                if(TARGET "${item}")
                    list(APPEND pending "${item}")
                elseif(item MATCHES "::" AND NOT item MATCHES "^::@")
                    # "::@(...)" items are CMake's own markers of the directory a link was stated
                    # in.
                    message(
                        FATAL_ERROR
                            "${target} links ${item}, which is not a target visible from "
                            "${CMAKE_CURRENT_SOURCE_DIR}, so its licence cannot reach "
                            "THIRD-PARTY-NOTICES.txt. Find its package in this directory or above "
                            "it, find it GLOBAL, or set CMAKE_FIND_PACKAGE_TARGETS_GLOBAL.")
                endif()
            endforeach()
        endforeach()
    endwhile()
    set(${out_var}
        ${linked}
        PARENT_SCOPE)
endfunction()

# Registers <license_file>, a path relative to the calling directory, as the licence of third-party
# work <target> compiles in that no Conan package accounts for: vendored sources, or art embedded
# as binary data. THIRD-PARTY-NOTICES.txt gives it a section named <name> whenever a runtime target
# of an opted-in package links <target>. A text the work's authors ask to accompany it, such as a
# trademark notice, is registered the same way, under the same <name>.
#
# package_register_third_party_license(<target> <name> <license_file>)
function(package_register_third_party_license target name license_file)
    # A function takes surplus arguments silently, and a dropped licence is a short notice.
    if(NOT ARGC EQUAL 3)
        message(FATAL_ERROR "package_register_third_party_license() takes <target> <name> "
                            "<license_file>, but was passed: ${ARGV}")
    endif()
    if(NOT TARGET ${target})
        message(FATAL_ERROR "Target '${target}' does not exist, so it cannot take a licence.")
    endif()
    # A section is recorded as "<name>|<file>", and a property holds a list.
    if(name MATCHES "[|;]")
        message(FATAL_ERROR "The third-party name '${name}' must hold neither '|' nor ';'.")
    endif()
    _package_make_paths_absolute(license_file "${license_file}")
    if(NOT EXISTS "${license_file}")
        message(FATAL_ERROR "The licence of ${name} does not exist at ${license_file}.")
    endif()

    # A property cannot be set through an alias.
    get_property(
        aliased
        TARGET ${target}
        PROPERTY ALIASED_TARGET)
    if(aliased)
        set(target ${aliased})
    endif()
    set_property(
        TARGET ${target}
        APPEND
        PROPERTY PACKAGE_BUILDER_THIRD_PARTY_LICENSES "${name}|${license_file}")
endfunction()

# Writes THIRD-PARTY-NOTICES.txt for <runtime_target>..., the project's runtime targets, into the
# project's binary directory, and installs it beside the executables. The file covers the union of
# what the targets link, whatever component each ships in, because one file has one content and
# only the union is never short. A program that opens its notices from the build tree copies the
# file from there.
#
# _package_install_third_party_notices(<runtime_target>...)
function(_package_install_third_party_notices)
    set(runtime_targets ${ARGN})
    _package_linked_targets(linked_targets ${runtime_targets})

    # One "<name>|<licence file>" entry per section: registered work under its registered name, a
    # Conan package under the namespace of the first of its targets the walk reaches.
    set(entries "")
    set(conan_packages "")
    foreach(target IN LISTS linked_targets)
        get_property(
            registered
            TARGET ${target}
            PROPERTY PACKAGE_BUILDER_THIRD_PARTY_LICENSES)
        list(APPEND entries ${registered})

        get_property(
            imported
            TARGET ${target}
            PROPERTY IMPORTED)
        if(imported)
            _package_conan_package_of(${target} conan_package)
            if(NOT conan_package STREQUAL "" AND NOT conan_package IN_LIST conan_packages)
                list(APPEND conan_packages "${conan_package}")
                string(REGEX REPLACE "::.*$" "" conan_name "${target}")
                _package_append_conan_licenses(entries "${conan_name}" "${conan_package}")
            endif()
        endif()
    endforeach()
    if(NOT entries)
        message(
            FATAL_ERROR
                "package_create(THIRD_PARTY_NOTICES) was passed in project ${PROJECT_NAME}, but "
                "its runtime targets link no third-party work THIRD-PARTY-NOTICES.txt can find.")
    endif()
    list(REMOVE_DUPLICATES entries)
    list(SORT entries CASE INSENSITIVE)

    set(rule "--------------------------------------------------------------------------------")
    set(notices "Third-party notices\n\nThis product includes the third-party work below. ")
    string(APPEND notices "Each section reproduces a licence or notice that comes with it.\n\n")

    set(licenses "")
    foreach(entry IN LISTS entries)
        string(FIND "${entry}" "|" separator)
        string(SUBSTRING "${entry}" 0 ${separator} name)
        math(EXPR license_start "${separator} + 1")
        string(SUBSTRING "${entry}" ${license_start} -1 license)
        list(APPEND licenses "${license}")

        cmake_path(GET license FILENAME license_name)
        file(READ "${license}" text)
        string(REPLACE "\r\n" "\n" text "${text}")
        string(APPEND notices "${rule}\n${name}: ${license_name}\n${rule}\n\n${text}\n")
    endforeach()

    # A licence edit, such as a dependency update's, reconfigures, so the notices never go stale.
    set_property(
        DIRECTORY
        APPEND
        PROPERTY CMAKE_CONFIGURE_DEPENDS ${licenses})

    # file(GENERATE) rewrites the file only when it changes, and evaluates generator expressions in
    # what it writes; "$<1:$>" writes a literal "$", so a licence that happens to hold "$<" is
    # reproduced as written.
    string(REPLACE "$<" "$<1:$><" notices "${notices}")
    set(notices_file "${PROJECT_BINARY_DIR}/THIRD-PARTY-NOTICES.txt")
    file(
        GENERATE
        OUTPUT "${notices_file}"
        CONTENT "${notices}")
    install(
        FILES "${notices_file}"
        DESTINATION "${CMAKE_INSTALL_BINDIR}"
        COMPONENT Runtime)
endfunction()
