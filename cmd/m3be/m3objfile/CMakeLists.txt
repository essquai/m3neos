# Needed to compile bootstrap.
add_library(m3objfile STATIC)
target_link_libraries(m3objfile PUBLIC m3ir)
include(sources.lst)
target_sources(m3objfile PRIVATE ${m3neos_SOURCES})
