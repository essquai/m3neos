# Needed to compile bootstrap.
add_library(m3x86 STATIC)
target_link_libraries(m3x86 PUBLIC neo m3ir m3objfile neoset)
include(sources.lst)
target_sources(m3x86 PRIVATE ${m3neos_SOURCES})
