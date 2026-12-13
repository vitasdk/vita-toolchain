#!/usr/bin/env python3
import sys
import os
import re
import shutil
import subprocess
import tempfile
import time

YAML_WITH_FIRMWARE = """
version: 2
firmware: 3.60
modules:
  SceLibKernel:
    nid: 0xCA94D18E
    libraries:
      SceLibKernel:
        nid: 0xCA94D18E
        functions:
          sceKernelGetThreadId: 0x25A118A4
        variables:
          SceKernelStackGuard: 0x3E5A5A5A
"""

YAML_WITHOUT_FIRMWARE = """
version: 2
modules:
  SceTestModule:
    nid: 0x12345678
    libraries:
      SceTestModule:
        nid: 0x12345678
        functions:
          sceTestFunction: 0xDEADBEEF
"""

def main():
    if len(sys.argv) < 2:
        print("Usage: test_libs_gen_2.py <path-to-vita-libs-gen-2>")
        sys.exit(1)
        
    libs_gen = sys.argv[1]
    
    with tempfile.TemporaryDirectory() as tmpdir:
        # Test 1: YAML with firmware
        yml1_path = os.path.join(tmpdir, "fw.yml")
        with open(yml1_path, "w") as f:
            f.write(YAML_WITH_FIRMWARE)
            
        out1_dir = os.path.join(tmpdir, "out1")
        os.makedirs(out1_dir, exist_ok=True)
        
        res1 = subprocess.run([libs_gen, f"-yml={yml1_path}", f"-output={out1_dir}"], capture_output=True, text=True)
        if res1.returncode != 0:
            print("Failed libs-gen-2 with firmware:", res1.stderr)
            sys.exit(1)
            
        # Verify generated Makefile or assembly stubs
        files1 = os.listdir(out1_dir)
        assert len(files1) > 0, "No output files generated from YAML with firmware"
        
        # Test 2: YAML without firmware (Issue #244 regression test)
        yml2_path = os.path.join(tmpdir, "nofw.yml")
        with open(yml2_path, "w") as f:
            f.write(YAML_WITHOUT_FIRMWARE)
            
        out2_dir = os.path.join(tmpdir, "out2")
        os.makedirs(out2_dir, exist_ok=True)
        
        res2 = subprocess.run([libs_gen, f"-yml={yml2_path}", f"-output={out2_dir}"], capture_output=True, text=True)
        if res2.returncode != 0:
            print("Failed libs-gen-2 without firmware (Issue #244):", res2.stderr)
            sys.exit(1)
            
        files2 = os.listdir(out2_dir)
        assert len(files2) > 0, "No output files generated from YAML without firmware"

        # Test 3: Build generated makefile with real make (and Make 3.x fallback)
        make_bin = shutil.which("make")
        if make_bin:
            tools_dir = os.path.join(tmpdir, "tools")
            os.makedirs(tools_dir, exist_ok=True)
            fake_as = os.path.join(tools_dir, "fake-as.py")
            fake_ar = os.path.join(tools_dir, "fake-ar.py")
            fake_ranlib = os.path.join(tools_dir, "fake-ranlib.py")
            for p, content in (
                (fake_as, "#!/usr/bin/env python3\nimport pathlib, sys\nout = pathlib.Path(sys.argv[sys.argv.index('-o') + 1])\nout.write_text('OBJ\\n')\n"),
                (fake_ar, "#!/usr/bin/env python3\nimport pathlib, sys\narchive = pathlib.Path(sys.argv[2])\nresp = sys.argv[3]\nassert resp.startswith('@')\nresp_path = pathlib.Path(resp[1:])\nassert resp_path.is_file(), f'missing response file {resp_path}'\nobjs = resp_path.read_text().split()\narchive.write_text('\\n'.join(objs) + '\\n')\n"),
                (fake_ranlib, "#!/usr/bin/env python3\n"),
            ):
                with open(p, "w") as f:
                    f.write(content)
                os.chmod(p, 0o755)

            for label, extra in (("default", []), ("make381", ["MAKE_VERSION=3.81"])):
                out_dir = os.path.join(tmpdir, f"build_{label}")
                os.makedirs(out_dir, exist_ok=True)
                gen = subprocess.run([libs_gen, f"-yml={yml1_path}", f"-output={out_dir}"], capture_output=True, text=True)
                assert gen.returncode == 0, gen.stderr

                res = subprocess.run(
                    [make_bin, "-C", out_dir, f"AS={fake_as}", f"AR={fake_ar}", f"RANLIB={fake_ranlib}", *extra],
                    capture_output=True, text=True,
                )
                assert res.returncode == 0, f"make ({label}) failed:\n{res.stdout}\n{res.stderr}"

                for arc_name, ext in (("libSceLibKernel_stub.a", "o"), ("libSceLibKernel_stub_weak.a", "wo")):
                    arc_path = os.path.join(out_dir, arc_name)
                    assert os.path.isfile(arc_path), f"missing {arc_path} ({label})"
                    members = open(arc_path).read().split()
                    assert f"SceLibKernel_SceLibKernel_sceKernelGetThreadId.{ext}" in members, members
                    assert f"SceLibKernel_SceLibKernel_SceKernelStackGuard.{ext}" in members, members

                leftover = [f for f in os.listdir(out_dir) if f.endswith((".o", ".wo", "-objs"))]
                assert not leftover, f"unexpected leftover files ({label}): {leftover}"

                clean = subprocess.run(
                    [make_bin, "-C", out_dir, "clean", *extra],
                    capture_output=True, text=True,
                )
                assert clean.returncode == 0, clean.stderr
                assert not os.path.exists(os.path.join(out_dir, "libSceLibKernel_stub.a"))
                assert not os.path.exists(os.path.join(out_dir, "clean-objs"))

            for label, extra in (("default", []), ("make381", ["MAKE_VERSION=3.81"])):
                inc_dir = os.path.join(tmpdir, f"build_inc_{label}")
                os.makedirs(inc_dir, exist_ok=True)
                gen_inc = subprocess.run([libs_gen, f"-yml={yml1_path}", f"-output={inc_dir}"], capture_output=True, text=True)
                assert gen_inc.returncode == 0, gen_inc.stderr

                old_obj = "SceLibKernel_SceLibKernel_sceKernelGetThreadId.o"
                new_obj = "SceLibKernel_SceLibKernel_SceKernelStackGuard.o"
                arc_name = "libSceLibKernel_stub.a"
                t0 = time.time() - 60

                for fname in os.listdir(inc_dir):
                    if fname.endswith(".S"):
                        os.utime(os.path.join(inc_dir, fname), (t0 - 10, t0 - 10))

                old_obj_path = os.path.join(inc_dir, old_obj)
                arc_path = os.path.join(inc_dir, arc_name)
                new_obj_path = os.path.join(inc_dir, new_obj)

                with open(old_obj_path, "w") as f:
                    f.write("OLD\n")
                os.utime(old_obj_path, (t0, t0))

                with open(arc_path, "w") as f:
                    f.write("EXISTING\n")
                os.utime(arc_path, (t0 + 10, t0 + 10))

                with open(new_obj_path, "w") as f:
                    f.write("NEW\n")
                os.utime(new_obj_path, (t0 + 20, t0 + 20))

                res_inc = subprocess.run(
                    [make_bin, "-C", inc_dir, arc_name, f"AS={fake_as}", f"AR={fake_ar}", f"RANLIB={fake_ranlib}", *extra],
                    capture_output=True, text=True,
                )
                assert res_inc.returncode == 0, f"incremental make ({label}) failed:\n{res_inc.stdout}\n{res_inc.stderr}"

                members = open(arc_path).read().split()
                assert members == [new_obj], f"expected only $? ({new_obj}) in {arc_name} ({label}), got {members}"
                assert not os.path.exists(old_obj_path), f"expected {old_obj} to be removed ({label})"
                assert not os.path.exists(new_obj_path), f"expected {new_obj} to be removed ({label})"

                leftover = [f for f in os.listdir(inc_dir) if f.endswith((".o", ".wo", "-objs"))]
                assert not leftover, f"unexpected leftover files in inc_dir ({label}): {leftover}"

            ver_out = subprocess.run([make_bin, "--version"], capture_output=True, text=True).stdout
            m = re.search(r"GNU Make (\d+)\.", ver_out)
            if m and int(m.group(1)) >= 4:
                big_yml = os.path.join(tmpdir, "big.yml")
                with open(big_yml, "w") as f:
                    f.write("version: 2\nfirmware: 3.60\nmodules:\n  BigMod:\n    nid: 0x11111111\n    libraries:\n      BigLib:\n        nid: 0x22222222\n        functions:\n")
                    for idx in range(1500):
                        f.write(f"          sceBigFunctionWithLongNameForArgMaxTest_{idx:04d}: 0x{0x30000000 + idx:08x}\n")
                big_dir = os.path.join(tmpdir, "build_big")
                os.makedirs(big_dir, exist_ok=True)
                gen_big = subprocess.run([libs_gen, f"-yml={big_yml}", f"-output={big_dir}"], capture_output=True, text=True)
                assert gen_big.returncode == 0, gen_big.stderr
                res_big = subprocess.run(
                    [make_bin, "-C", big_dir, "-j4", f"AS={fake_as}", f"AR={fake_ar}", f"RANLIB={fake_ranlib}"],
                    capture_output=True, text=True,
                )
                assert res_big.returncode == 0, f"large make failed:\n{res_big.stdout}\n{res_big.stderr}"
                for arc_name in ("libBigMod_stub.a", "libBigMod_stub_weak.a"):
                    members = open(os.path.join(big_dir, arc_name)).read().split()
                    assert len(members) == 1500, f"expected 1500 members in {arc_name}, got {len(members)}"
                leftover = [f for f in os.listdir(big_dir) if f.endswith((".o", ".wo", "-objs"))]
                assert not leftover, f"unexpected leftover files in big_dir: {leftover}"
                clean_big = subprocess.run([make_bin, "-C", big_dir, "clean"], capture_output=True, text=True)
                assert clean_big.returncode == 0, clean_big.stderr
                assert not os.path.exists(os.path.join(big_dir, "libBigMod_stub.a"))

    print("test_libs_gen_2: ALL TESTS PASSED")

if __name__ == "__main__":
    main()
