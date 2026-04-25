cmake_minimum_required(VERSION 3.22)
project(jni_hello LANGUAGES C)

add_library(hello SHARED hello.c)
find_library(log-lib log)
target_link_libraries(hello PRIVATE ${log-lib})
target_compile_options(hello PRIVATE -Wall -Wextra -fvisibility=hidden)
set_target_properties(hello PROPERTIES
    C_VISIBILITY_PRESET hidden
    LINK_FLAGS "-Wl,--build-id=none -Wl,--no-undefined")
