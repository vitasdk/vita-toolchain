#!/usr/bin/env python3
import os
import re
import shutil
import stat
import subprocess
import sys
import tempfile


def write_executable(path, content):
    with open(path, "w") as f:
        f.write(content)
    st = os.stat(path)
    os.chmod(path, st.st_mode | stat.S_IEXEC)


def main():
    if len(sys.argv) < 2:
        print("Usage: test_cmake_stubs_jobserver.py <path-to-vita.cmake>")
        sys.exit(1)

    vita_cmake = sys.argv[1]
    fixture_dir = os.path.join(os.path.dirname(__file__), "fixtures", "cmake_stubs_jobserver")

    with tempfile.TemporaryDirectory() as tmpdir:
        fake_export = os.path.join(tmpdir, "fake-elf-export.sh")
        write_executable(fake_export, """#!/bin/sh
set -e
# Last argument is the output YAML path.
for last; do :; done
: > "$last"
""")

        fake_libs_gen = os.path.join(tmpdir, "fake-libs-gen.sh")
        write_executable(fake_libs_gen, """#!/bin/sh
set -e
# Last argument is the output directory.
for last; do :; done
out_dir="$last"
mkdir -p "$out_dir"
cat > "$out_dir/CMakeLists.txt" <<'EOF'
cmake_minimum_required(VERSION 3.16)
project(demo_stubs NONE)
set(out_dir "${CMAKE_CURRENT_BINARY_DIR}")
if(DEFINED VITA_STUBS_OUTPUT_DIRECTORY)
  set(out_dir "${VITA_STUBS_OUTPUT_DIRECTORY}")
endif()
add_custom_target(demo_stubs ALL
  COMMAND "${CMAKE_COMMAND}" -E touch "${out_dir}/libdemo_stub.a" "${out_dir}/libdemo_stub_weak.a"
)
EOF
""")

        # 1. Unix Makefiles: recipe must use $(MAKE) so GNU Make passes the
        # jobserver and avoids "warning: jobserver unavailable: using -j1".
        make_build = os.path.join(tmpdir, "build-make")
        res = subprocess.run([
            "cmake", "-S", fixture_dir, "-B", make_build,
            f"-DVITA_CMAKE={vita_cmake}",
            f"-DVITA_ELF_EXPORT={fake_export}",
            f"-DVITA_LIBS_GEN={fake_libs_gen}",
            "-G", "Unix Makefiles",
        ], capture_output=True, text=True)
        if res.returncode != 0:
            print("cmake configure (Unix Makefiles) failed:", res.stderr)
            sys.exit(1)

        build_make = os.path.join(make_build, "CMakeFiles", "stubs_demo.dir", "build.make")
        with open(build_make) as f:
            content = f.read()

        assert re.search(r'^\t\$\(MAKE\) -C \S+/stubs_demo-build$', content, re.MULTILINE), \
            f"Expected '$(MAKE) -C .../stubs_demo-build' in {build_make}, got:\n{content}"
        assert not re.search(r'^\tmake -C \S+/stubs_demo', content, re.MULTILINE), \
            f"Did not expect bare 'make -C' in {build_make}"

        if shutil.which("make"):
            build_res = subprocess.run(
                ["make", "-C", make_build, "-j2", "stubs_demo"],
                capture_output=True, text=True
            )
            if build_res.returncode != 0:
                print("make -j2 stubs_demo failed:", build_res.stdout, build_res.stderr)
                sys.exit(1)
            combined = build_res.stdout + build_res.stderr
            assert "jobserver unavailable" not in combined, \
                f"Unexpected jobserver warning during parallel make:\n{combined}"
            assert os.path.isfile(os.path.join(make_build, "libdemo_stub.a")), \
                "Expected libdemo_stub.a to be copied to parent build dir"
            assert os.path.isfile(os.path.join(make_build, "libdemo_stub_weak.a")), \
                "Expected libdemo_stub_weak.a to be copied to parent build dir"

        # 2. Ninja (when available): must NOT emit literal $(MAKE), which Ninja
        # does not expand and would pass to /bin/sh as command substitution.
        if shutil.which("ninja"):
            ninja_build = os.path.join(tmpdir, "build-ninja")
            res = subprocess.run([
                "cmake", "-S", fixture_dir, "-B", ninja_build,
                f"-DVITA_CMAKE={vita_cmake}",
                f"-DVITA_ELF_EXPORT={fake_export}",
                f"-DVITA_LIBS_GEN={fake_libs_gen}",
                "-G", "Ninja",
            ], capture_output=True, text=True)
            if res.returncode != 0:
                print("cmake configure (Ninja) failed:", res.stderr)
                sys.exit(1)

            with open(os.path.join(ninja_build, "build.ninja")) as f:
                ninja_content = f.read()

            assert "$(MAKE)" not in ninja_content, \
                "Ninja build file must not contain literal '$(MAKE)'"
            assert re.search(r'--build \S+/stubs_demo-build', ninja_content), \
                "Expected '--build .../stubs_demo-build' in build.ninja"

    print("test_cmake_stubs_jobserver: ALL TESTS PASSED")


if __name__ == "__main__":
    main()
