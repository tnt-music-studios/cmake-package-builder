# An imported target is visible only here and below, so the root's walk cannot see this one.
add_library(Invisible::invisible INTERFACE IMPORTED)
add_library(test_invisible_user INTERFACE)
target_link_libraries(test_invisible_user INTERFACE Invisible::invisible)
