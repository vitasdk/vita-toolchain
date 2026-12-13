## Copyright (C) 2016 Yifan Lu
##
## This software may be modified and distributed under the terms
## of the MIT license.  See the LICENSE file for details.

## Advanced users may be interested in setting the following
##   - VITA_ELF_CREATE_FLAGS
##   - VITA_MAKE_FSELF_FLAGS
##   - VITA_ELF_EXPORT_FLAGS
##   - VITA_LIBS_GEN_FLAGS
##   - VITA_MKSFOEX_FLAGS
##   - VITA_PACK_VPK_FLAGS

cmake_minimum_required( VERSION 3.16 )

include_guard()

include(CMakeParseArguments)

##################################################
## MACRO: vita_create_self
##
## Generate a SELF from an ARM EABI ELF
##   vita_create_self(target source
##                    [CONFIG file | GEN_EXPORTS file]
##                    [UNCOMPRESSED]
##                    [UNSAFE]
##                    [SECRETSAFE]
##                    [STRIPPED]
##                    [NOASLR]
##                    [REL_OPTIMIZE]
##                    [ATTRIBUTE attr]
##                    [MEMSIZE size]
##                    [MODULE_ENTRY entrypoints]
##
## @param target
##   A CMake custom target of this given name
## @param source
##   The ARM EABI ELF target (from add_executable for example)
##   or path to a provided ELF file
## @param[opt] UNCOMPRESSED
##   Do NOT compress the result SELF (compression is default)
## @param[opt] UNSAFE
##   The homebrew uses private/system APIs and requires extended permissions
## @param[opt] SECRETSAFE
##   Generate a secret-safe eboot (vita-make-fself -ss) instead of a safe one.
##   Do not use this if you don't know what it does. Takes priority over UNSAFE.
## @param[opt] STRIPPED
##   Strip the ELF while converting to Sony ELF format
## @param[opt] NOASLR
##   Disable ASLR for the process main module
## @param[opt] REL_OPTIMIZE
##   Optimize relocations in the output binary
## @param[opt] CONFIG file
##   Path to a YAML config file defining exports and other optional information
## @param[opt] GEN_EXPORTS file
##   Path to the auto-generated YAML config file defining exports and other information
## @param[opt] ATTRIBUTE attr
##   Set the system app attribute field
## @param[opt] MEMSIZE size
##   Set the system app memory budget in KiB
## @param[opt] MODULE_ENTRY
##   Set the primary entrypoints for the module. Set as string using format "start,stop,exit"
##
macro(vita_create_self target source)
  set(VITA_ELF_CREATE_FLAGS "${VITA_ELF_CREATE_FLAGS}" CACHE STRING "vita-elf-create flags")
  set(VITA_MAKE_FSELF_FLAGS "${VITA_MAKE_FSELF_FLAGS}" CACHE STRING "vita-make-fself flags")
  set(_vita_create_self_elf_create_flags "${VITA_ELF_CREATE_FLAGS}")
  set(_vita_create_self_make_fself_flags "${VITA_MAKE_FSELF_FLAGS}")

  set(options UNCOMPRESSED UNSAFE SECRETSAFE STRIPPED NOASLR REL_OPTIMIZE)
  set(oneValueArgs CONFIG GEN_EXPORTS ATTRIBUTE MEMSIZE MODULE_ENTRY)
  cmake_parse_arguments(vita_create_self "${options}" "${oneValueArgs}" "" ${ARGN})

  if(vita_create_self_CONFIG AND vita_create_self_GEN_EXPORTS)
    message( FATAL_ERROR "vita_create_self: GEN_EXPORTS and CONFIG cannot be used together")
  endif()

  if(vita_create_self_CONFIG AND vita_create_self_MODULE_ENTRY)
    message( FATAL_ERROR "vita_create_self: MODULE_ENTRY and CONFIG cannot be used together")
  endif()

  if(vita_create_self_CONFIG)
    get_filename_component(fconfig ${vita_create_self_CONFIG} ABSOLUTE)
    set(_vita_create_self_elf_create_flags "${_vita_create_self_elf_create_flags} -e ${fconfig}")
  endif()
  if(vita_create_self_GEN_EXPORTS)
    get_filename_component(fconfig ${vita_create_self_GEN_EXPORTS} ABSOLUTE)
    set(_vita_create_self_elf_create_flags "${_vita_create_self_elf_create_flags} -g ${fconfig}")
  endif()
  if(vita_create_self_MODULE_ENTRY)
    set(_vita_create_self_elf_create_flags "${_vita_create_self_elf_create_flags} -m ${vita_create_self_MODULE_ENTRY}")
  endif()
  if(vita_create_self_STRIPPED)
    set(_vita_create_self_elf_create_flags "${_vita_create_self_elf_create_flags} -s")
  endif()
  if(NOT vita_create_self_UNCOMPRESSED)
    set(_vita_create_self_make_fself_flags "${_vita_create_self_make_fself_flags} -c")
  endif()
  if(vita_create_self_ATTRIBUTE)
    set(_vita_create_self_make_fself_flags "${_vita_create_self_make_fself_flags} -at ${vita_create_self_ATTRIBUTE}")
  endif()
  if(vita_create_self_MEMSIZE)
    set(_vita_create_self_make_fself_flags "${_vita_create_self_make_fself_flags} -m ${vita_create_self_MEMSIZE}")
  endif()
  if(vita_create_self_SECRETSAFE)
    set(_vita_create_self_make_fself_flags "${_vita_create_self_make_fself_flags} -ss")
  elseif(NOT vita_create_self_UNSAFE)
    set(_vita_create_self_make_fself_flags "${_vita_create_self_make_fself_flags} -s")
  endif()

  if(vita_create_self_NOASLR)
    set(_vita_create_self_make_fself_flags "${_vita_create_self_make_fself_flags} -na")
  endif()

  ## check source for being a target, otherwise it is a file path
  if(TARGET ${source})
    set(sourcepath "$<TARGET_FILE:${source}>")
    set(sourcefile ${source})
    set(targetname "${source}-velf")
  else()
    set(sourcepath ${source})
    get_filename_component(sourcefile ${sourcepath} NAME)
    set(targetname "${sourcefile}-velf")
  endif()

  ## VELF command
  separate_arguments(_elf_create_flags NATIVE_COMMAND "${_vita_create_self_elf_create_flags}")

  if(vita_create_self_REL_OPTIMIZE)
    if(${CMAKE_VERSION} VERSION_LESS "3.20.0")
      add_custom_target(${targetname} ALL
        COMMAND ${VITA_ELF_CREATE} ${_elf_create_flags} ${sourcepath} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
        COMMAND ${VITA_PSP2RELA} -src=${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf -dst=${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
        DEPENDS ${sourcepath}
        COMMENT "Converting to Sony ELF ${sourcefile}.velf" VERBATIM
      )
      # Little hack to ensure proper dependencies in the absence of BYPRODUCTS
      add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
        COMMAND ${CMAKE_COMMAND} -E touch_nocreate ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
        DEPENDS ${targetname}
      )
      if (vita_create_self_GEN_EXPORTS)
        add_custom_command(OUTPUT ${fconfig}
          COMMAND ${CMAKE_COMMAND} -E touch_nocreate ${fconfig}
          DEPENDS ${targetname}
        )
      endif()
    else()
      if(vita_create_self_GEN_EXPORTS)
        add_custom_target(${targetname} ALL
          COMMAND ${VITA_ELF_CREATE} ${_elf_create_flags} ${sourcepath} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          COMMAND ${VITA_PSP2RELA} -src=${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf -dst=${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          DEPENDS ${sourcepath}
          BYPRODUCTS ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf ${fconfig}
          COMMENT "Converting to Sony ELF ${sourcefile}.velf" VERBATIM
        )
      else()
        add_custom_target(${targetname} ALL
          COMMAND ${VITA_ELF_CREATE} ${_elf_create_flags} ${sourcepath} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          COMMAND ${VITA_PSP2RELA} -src=${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf -dst=${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          DEPENDS ${sourcepath}
          BYPRODUCTS ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          COMMENT "Converting to Sony ELF ${sourcefile}.velf" VERBATIM
        )
      endif()
    endif()
  else()
    if(${CMAKE_VERSION} VERSION_LESS "3.20.0")
      add_custom_target(${targetname} ALL
        COMMAND ${VITA_ELF_CREATE} ${_elf_create_flags} ${sourcepath} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
        DEPENDS ${sourcepath}
        COMMENT "Converting to Sony ELF ${sourcefile}.velf" VERBATIM
      )
      # Little hack to ensure proper dependencies in the absence of BYPRODUCTS
      add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
        COMMAND ${CMAKE_COMMAND} -E touch_nocreate ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
        DEPENDS ${targetname}
      )
      if (vita_create_self_GEN_EXPORTS)
        add_custom_command(OUTPUT ${fconfig}
          COMMAND ${CMAKE_COMMAND} -E touch_nocreate ${fconfig}
          DEPENDS ${targetname}
        )
      endif()
    else()
      if(vita_create_self_GEN_EXPORTS)
        add_custom_target(${targetname} ALL
          COMMAND ${VITA_ELF_CREATE} ${_elf_create_flags} ${sourcepath} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          DEPENDS ${sourcepath}
          BYPRODUCTS ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf ${fconfig}
          COMMENT "Converting to Sony ELF ${sourcefile}.velf" VERBATIM
        )
      else()
        add_custom_target(${targetname} ALL
          COMMAND ${VITA_ELF_CREATE} ${_elf_create_flags} ${sourcepath} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          DEPENDS ${sourcepath}
          BYPRODUCTS ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
          COMMENT "Converting to Sony ELF ${sourcefile}.velf" VERBATIM
        )
      endif()
    endif()
  endif()

  set(self_outfile ${CMAKE_CURRENT_BINARY_DIR}/${target}.out)

  ## SELF command
  separate_arguments(_make_fself_flags NATIVE_COMMAND "${_vita_create_self_make_fself_flags}")

  if(vita_create_self_REL_OPTIMIZE)
    add_custom_command(OUTPUT ${self_outfile}
      COMMAND ${VITA_MAKE_FSELF} ${_make_fself_flags} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf ${self_outfile}
      COMMAND ${VITA_PSP2RELA} -src=${self_outfile} -dst=${self_outfile}
      DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
      COMMENT "Creating SELF ${target}"
      VERBATIM
    )
  else()
    add_custom_command(OUTPUT ${self_outfile}
      COMMAND ${VITA_MAKE_FSELF} ${_make_fself_flags} ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf ${self_outfile}
      DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/${sourcefile}.velf
      COMMENT "Creating SELF ${target}"
      VERBATIM
    )
  endif()

  ## SELF target
  if(${CMAKE_VERSION} VERSION_LESS "3.20.0")
    add_custom_target(${target}
      ALL
      DEPENDS ${self_outfile}
      COMMAND ${CMAKE_COMMAND} -E copy "${self_outfile}" "${target}"
    )
  else()
    add_custom_target(${target}-self
      ALL
      DEPENDS ${self_outfile}
      COMMAND ${CMAKE_COMMAND} -E copy "${self_outfile}" "${target}"
      BYPRODUCTS ${target}
    )
  endif()

  if(TARGET ${source})
    if(${CMAKE_VERSION} VERSION_LESS "3.20.0")
      add_dependencies(${target} ${source})
    else()
      add_dependencies(${target}-self ${source})
    endif()
  endif()

  unset(_vita_create_self_elf_create_flags)
  unset(_vita_create_self_make_fself_flags)
  unset(_elf_create_flags)
  unset(_make_fself_flags)
endmacro(vita_create_self)
##################################################

##################################################
## MACRO: vita_create_stubs
##
## Generate stub libraries from a Sony ELF and config file
##   vita_create_stubs(target-dir source config
##                     [KERNEL])
##
## @param target-dir
##   A CMake custom target of this given name (will be a directory containing
##   the stubs)
## @param source
##   The ARM EABI ELF target (from add_executable for example)
## @param config
##   Path to a YAML config file defining exports
## @param[opt] KERNEL
##   Specifies that this module makes kernel exports
## @param[opt] GEN_EXPORTS
##   Specifies that this module's exports have been dynamically generated
##
macro(vita_create_stubs target-dir source config)
  set(VITA_ELF_EXPORT_FLAGS "${VITA_ELF_EXPORT_FLAGS}" CACHE STRING "vita-elf-export flags")
  set(VITA_LIBS_GEN_FLAGS "${VITA_LIBS_GEN_FLAGS}" CACHE STRING "vita-libs-gen flags")

  set(options KERNEL GEN_EXPORTS)
  cmake_parse_arguments(vita_create_stubs "${options}" "" "" ${ARGN})

  if(vita_create_stubs_KERNEL)
    set(kind kernel)
  else()
    set(kind user)
  endif()

  ## check source for being a target, otherwise it is a file path
  if(TARGET ${source})
    set(sourcepath "$<TARGET_FILE:${source}>")
    set(sourcefile ${source})
  else()
    set(sourcepath ${source})
    get_filename_component(sourcefile ${sourcepath} NAME)
  endif()

  set(target_yml ${CMAKE_CURRENT_BINARY_DIR}/${target-dir}.yml)

  ## ELF EXPORT command
  separate_arguments(_elf_export_flags NATIVE_COMMAND "${VITA_ELF_EXPORT_FLAGS}")
  get_filename_component(fconfig ${config} ABSOLUTE)

  if (vita_create_stubs_GEN_EXPORTS)
    if(TARGET ${source})
      set(target-lib "${source}")
    else()
      get_filename_component(target-lib ${sourcepath} NAME_WE)
    endif()
  else()
    file(READ ${fconfig} fconfig_content)
    string(REGEX REPLACE ":.+" "" target-lib ${fconfig_content})
  endif()

  add_custom_command(OUTPUT ${target_yml}
    COMMAND ${VITA_ELF_EXPORT} ${kind} ${_elf_export_flags} ${sourcepath} ${fconfig} ${target_yml}
    DEPENDS ${sourcepath}
    DEPENDS ${fconfig}
    COMMENT "Generating imports YAML for ${sourcefile}"
    VERBATIM
  )

  ## ELF EXPORT target
  separate_arguments(_libs_gen_flags NATIVE_COMMAND "${VITA_LIBS_GEN_FLAGS}")

  set(stub_lib lib${target-lib}_stub.a)
  set(stub_weak_lib lib${target-lib}_stub_weak.a)
  set(_vita_stubs_source_dir "${CMAKE_CURRENT_BINARY_DIR}/${target-dir}")
  set(_vita_stubs_build_dir "${CMAKE_CURRENT_BINARY_DIR}/${target-dir}-build")
  set(_vita_stubs_output "${CMAKE_CURRENT_BINARY_DIR}/${stub_lib}")
  set(_vita_stubs_weak_output "${CMAKE_CURRENT_BINARY_DIR}/${stub_weak_lib}")
  set(_vita_stubs_stamp "${CMAKE_CURRENT_BINARY_DIR}/${target-dir}.stamp")

  set(_vita_stubs_configure_args
    -S "${_vita_stubs_source_dir}"
    -B "${_vita_stubs_build_dir}"
    -G "${CMAKE_GENERATOR}"
  )
  if(CMAKE_GENERATOR_PLATFORM)
    list(APPEND _vita_stubs_configure_args -A "${CMAKE_GENERATOR_PLATFORM}")
  endif()
  if(CMAKE_GENERATOR_TOOLSET)
    list(APPEND _vita_stubs_configure_args -T "${CMAKE_GENERATOR_TOOLSET}")
  endif()
  if(CMAKE_MAKE_PROGRAM)
    list(APPEND _vita_stubs_configure_args "-DCMAKE_MAKE_PROGRAM:FILEPATH=${CMAKE_MAKE_PROGRAM}")
  endif()
  if(CMAKE_TOOLCHAIN_FILE)
    list(APPEND _vita_stubs_configure_args "-DCMAKE_TOOLCHAIN_FILE:FILEPATH=${CMAKE_TOOLCHAIN_FILE}")
  endif()
  if(CMAKE_BUILD_TYPE)
    list(APPEND _vita_stubs_configure_args "-DCMAKE_BUILD_TYPE:STRING=${CMAKE_BUILD_TYPE}")
  endif()
  list(APPEND _vita_stubs_configure_args
    "-DVITA_STUBS_OUTPUT_DIRECTORY:PATH=${_vita_stubs_source_dir}"
  )

  if(CMAKE_GENERATOR MATCHES "(Unix|MSYS|MinGW) Makefiles$")
    set(_vita_stubs_build_cmd "$(MAKE)" -C "${_vita_stubs_build_dir}")
  else()
    set(_vita_stubs_build_cmd ${CMAKE_COMMAND} --build "${_vita_stubs_build_dir}")
    if(CMAKE_CONFIGURATION_TYPES)
      list(APPEND _vita_stubs_build_cmd --config "$<CONFIG>")
    endif()
  endif()

  add_custom_command(
    OUTPUT "${_vita_stubs_stamp}"
    COMMAND ${VITA_LIBS_GEN} -c ${_libs_gen_flags} "${target_yml}" "${_vita_stubs_source_dir}"
    COMMAND ${CMAKE_COMMAND} ${_vita_stubs_configure_args}
    COMMAND ${_vita_stubs_build_cmd}
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
      "${_vita_stubs_source_dir}/${stub_lib}"
      "${_vita_stubs_output}"
    COMMAND ${CMAKE_COMMAND} -E copy_if_different
      "${_vita_stubs_source_dir}/${stub_weak_lib}"
      "${_vita_stubs_weak_output}"
    COMMAND ${CMAKE_COMMAND} -E touch "${_vita_stubs_stamp}"
    DEPENDS "${target_yml}"
    COMMENT "Building stubs ${target-dir}"
    COMMAND_EXPAND_LISTS
    VERBATIM
  )

  add_custom_target(${target-dir}
    ALL
    DEPENDS "${_vita_stubs_stamp}"
  )

  set_property(DIRECTORY APPEND PROPERTY ADDITIONAL_CLEAN_FILES
    "${_vita_stubs_source_dir}"
    "${_vita_stubs_build_dir}"
    "${_vita_stubs_output}"
    "${_vita_stubs_weak_output}"
  )

  add_custom_target(${stub_lib}
    ALL
    DEPENDS ${target-dir}
  )

  add_custom_target(${stub_weak_lib}
    ALL
    DEPENDS ${target-dir}
  )

  if(TARGET ${source})
    add_dependencies(${target-dir} ${source})
  endif()

  unset(_elf_export_flags)
  unset(_libs_gen_flags)
  unset(_vita_stubs_source_dir)
  unset(_vita_stubs_build_dir)
  unset(_vita_stubs_output)
  unset(_vita_stubs_weak_output)
  unset(_vita_stubs_stamp)
  unset(_vita_stubs_configure_args)
  unset(_vita_stubs_build_cmd)
endmacro(vita_create_stubs)
##################################################

##################################################
## MACRO: vita_create_vpk
##
## Creates a homebrew VPK from a SELF
##   vita_create_vpk(target titleid eboot
##                   [VERSION version]
##                   [NAME name]
##                   [FILE path dest])
##
## @param target
##   A CMake custom target of this given name
## @param titleid
##   A nine character identifier for this homebrew. The recommended format is
##   XXXXYYYYY where XXXX is an author unique identifier and YYYYY is a number.
## @param eboot
##   The SELF target (from vita_create_self for example)
##   or path to a provided SELF file
## @param[opt] VERSION
##   A version string
## @param[opt] NAME
##   The display name under the bubble in LiveArea
## @param[opt] FILE
##   Add an additional file at path to dest in the vpk (there can be multiple
##   of this parameter).
##
macro(vita_create_vpk target titleid eboot)
  set(VITA_MKSFOEX_FLAGS "${VITA_MKSFOEX_FLAGS}" CACHE STRING "vita-mksfoex flags")
  set(VITA_PACK_VPK_FLAGS "${VITA_PACK_VPK_FLAGS}" CACHE STRING "vita-pack-vpk flags")
  set(_vita_create_vpk_mksfoex_flags "${VITA_MKSFOEX_FLAGS}")
  set(_vita_create_vpk_pack_vpk_flags "${VITA_PACK_VPK_FLAGS}")
  set(_vita_create_vpk_resources)

  set(oneValueArgs VERSION NAME)
  set(multiValueArgs FILE)
  cmake_parse_arguments(vita_create_vpk "" "${oneValueArgs}" "${multiValueArgs}" ${ARGN})

  list(LENGTH vita_create_vpk_FILE left)
  while(left GREATER 0)
    if(left EQUAL 1)
      message(FATAL_ERROR "Invalid number of arguments")
    endif()
    list(GET vita_create_vpk_FILE 0 fname)
    list(GET vita_create_vpk_FILE 1 fdest)
    get_filename_component(fpath ${fname} ABSOLUTE)
    list(APPEND _vita_create_vpk_resources "${fpath}")
    list(REMOVE_AT vita_create_vpk_FILE 0 1)
    set(_vita_create_vpk_pack_vpk_flags "${_vita_create_vpk_pack_vpk_flags} -a ${fpath}=${fdest}")
    list(LENGTH vita_create_vpk_FILE left)
  endwhile()

  if(vita_create_vpk_VERSION)
    string(REGEX MATCH "^[0-9][0-9]\\.[0-9][0-9]$" IS_VALID_VERSION "${vita_create_vpk_VERSION}")
    if(NOT IS_VALID_VERSION)
        message(FATAL_ERROR "Invalid version '${vita_create_vpk_VERSION}' change to format ##.##")
    endif()
    set(_vita_create_vpk_mksfoex_flags "${_vita_create_vpk_mksfoex_flags} -s APP_VER=${vita_create_vpk_VERSION}")
  endif()
  set(_vita_create_vpk_mksfoex_flags "${_vita_create_vpk_mksfoex_flags} -s TITLE_ID=${titleid}")
  if(NOT vita_create_vpk_NAME)
    set(vita_create_vpk_NAME "${PROJECT_NAME}")
  endif()

  ## check eboot for being a target, otherwise it is a file path
  if(TARGET ${eboot})
    set(sourcepath ${CMAKE_CURRENT_BINARY_DIR}/${eboot})
  elseif(TARGET ${eboot}-self)
    set(sourcepath ${CMAKE_CURRENT_BINARY_DIR}/${eboot})
  else()
    set(sourcepath ${eboot})
  endif()
  get_filename_component(sourcefile ${sourcepath} NAME)

  ## PARAM.SFO command
  separate_arguments(_mkfoex_flags NATIVE_COMMAND "${_vita_create_vpk_mksfoex_flags}")
  add_custom_command(OUTPUT ${CMAKE_CURRENT_BINARY_DIR}/${target}_param.sfo
    COMMAND ${VITA_MKSFOEX} ${_mkfoex_flags} ${vita_create_vpk_NAME} ${CMAKE_CURRENT_BINARY_DIR}/${target}_param.sfo
    DEPENDS ${sourcepath}
    COMMENT "Generating param.sfo for ${target}"
    VERBATIM
  )

  set(vpk_outfile ${CMAKE_CURRENT_BINARY_DIR}/${target}.out)

  ## VPK command
  separate_arguments(_pack_vpk_flags NATIVE_COMMAND "${_vita_create_vpk_pack_vpk_flags}")
  add_custom_command(OUTPUT ${vpk_outfile}
    COMMAND ${VITA_PACK_VPK} ${_pack_vpk_flags} -s ${CMAKE_CURRENT_BINARY_DIR}/${target}_param.sfo -b ${sourcepath} ${vpk_outfile}
    DEPENDS ${CMAKE_CURRENT_BINARY_DIR}/${target}_param.sfo
    DEPENDS ${sourcepath}
    DEPENDS ${_vita_create_vpk_resources}
    COMMENT "Building vpk ${target}"
  )

  ## VPK target
  if(${CMAKE_VERSION} VERSION_LESS "3.20.0")
    add_custom_target(${target}
      ALL
      DEPENDS ${vpk_outfile}
      COMMAND ${CMAKE_COMMAND} -E copy "${vpk_outfile}" "${target}"
    )
  else()
    add_custom_target(${target}-vpk
      ALL
      DEPENDS ${vpk_outfile}
      COMMAND ${CMAKE_COMMAND} -E copy "${vpk_outfile}" "${target}"
      BYPRODUCTS ${target}
    )
  endif()

  if(TARGET ${eboot})
    if(${CMAKE_VERSION} VERSION_LESS "3.20.0")
      add_dependencies(${target} ${eboot})
    else()
      add_dependencies(${target}-vpk ${eboot})
    endif()
  endif()

  unset(_vita_create_vpk_mksfoex_flags)
  unset(_vita_create_vpk_pack_vpk_flags)
  unset(_mkfoex_flags)
  unset(_pack_vpk_flags)
  unset(_vita_create_vpk_resources)
endmacro(vita_create_vpk)
##################################################
