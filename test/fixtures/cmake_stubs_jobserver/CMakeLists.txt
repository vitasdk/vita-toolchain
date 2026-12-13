cmake_minimum_required(VERSION 3.16)
project(cmake_stubs_jobserver_test NONE)

set(VITA_ELF_CREATE "true")
if(NOT DEFINED VITA_ELF_EXPORT)
  set(VITA_ELF_EXPORT "true")
endif()
if(NOT DEFINED VITA_LIBS_GEN)
  set(VITA_LIBS_GEN "true")
endif()
set(VITA_LIBS_GEN_2 "true")
set(VITA_MAKE_FSELF "true")
set(VITA_PACK_VPK "true")

include(${VITA_CMAKE})

vita_create_stubs(stubs_demo "${CMAKE_CURRENT_SOURCE_DIR}/dummy.bin" "${CMAKE_CURRENT_SOURCE_DIR}/exports.yml")
