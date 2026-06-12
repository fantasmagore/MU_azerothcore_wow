add_library(mod-mucore INTERFACE)

target_sources(mod-mucore
    INTERFACE
        ${CMAKE_CURRENT_SOURCE_DIR}/src/mod_mucore.cpp
)

target_include_directories(mod-mucore
    INTERFACE
        ${CMAKE_CURRENT_SOURCE_DIR}/src
)
