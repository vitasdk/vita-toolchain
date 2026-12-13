find_package(Python3 COMPONENTS Interpreter REQUIRED)

add_test(NAME test_mksfoex
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_mksfoex.py $<TARGET_FILE:vita-mksfoex>
)

add_test(NAME test_pack_vpk
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_pack_vpk.py $<TARGET_FILE:vita-pack-vpk>
)

add_test(NAME test_libs_gen
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_libs_gen.py $<TARGET_FILE:vita-libs-gen>
)

add_test(NAME test_libs_gen_2
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_libs_gen_2.py $<TARGET_FILE:vita-libs-gen-2>
)

add_test(NAME test_elf_create
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_elf_create.py $<TARGET_FILE:vita-elf-create>
)

add_test(NAME test_make_fself
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_make_fself.py $<TARGET_FILE:vita-make-fself> $<TARGET_FILE:psp2rela>
)

add_test(NAME test_cmake_sourcepath
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_cmake_sourcepath.py ${CMAKE_SOURCE_DIR}/cmake_toolchain/vita.cmake
)

add_test(NAME test_cmake_secretsafe
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_cmake_secretsafe.py ${CMAKE_SOURCE_DIR}/cmake_toolchain/vita.cmake
)

add_test(NAME test_cmake_stubs_jobserver
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_cmake_stubs_jobserver.py ${CMAKE_SOURCE_DIR}/cmake_toolchain/vita.cmake
)

add_test(NAME test_cmake_flag_isolation
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_cmake_flag_isolation.py ${CMAKE_SOURCE_DIR}/cmake_toolchain/vita.cmake
)

add_test(NAME test_pkg_config_unix
  COMMAND ${Python3_EXECUTABLE} ${CMAKE_CURRENT_SOURCE_DIR}/test_pkg_config_unix.py ${CMAKE_SOURCE_DIR}/pkgconfig/arm-vita-eabi-pkg-config
)

add_test(NAME test_cmake_host_tools
  COMMAND ${Python3_EXECUTABLE}
    ${CMAKE_CURRENT_SOURCE_DIR}/test_cmake_host_tools.py
    ${CMAKE_SOURCE_DIR}/cmake_toolchain/vita.cmake
    ${CMAKE_SOURCE_DIR}/cmake_toolchain/vita.toolchain.cmake
)

add_test(NAME test_cmake_stubs
  COMMAND ${Python3_EXECUTABLE}
    ${CMAKE_CURRENT_SOURCE_DIR}/test_cmake_stubs.py
    ${CMAKE_SOURCE_DIR}/cmake_toolchain/vita.cmake
    $<TARGET_FILE:vita-libs-gen>
)
