#!/usr/bin/env python3
import sys
import os
import shutil
import subprocess
import tempfile

# Original repro from #95: a root-level "version" key used to fall into the
# "unknow tag" warning path in read_vita_imports() instead of being accepted
# as a no-op, on the way to a reported crash.
YAML_WITH_VERSION = """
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

def main():
    if len(sys.argv) < 2:
        print("Usage: test_libs_gen.py <path-to-vita-libs-gen>")
        sys.exit(1)

    libs_gen = sys.argv[1]

    with tempfile.TemporaryDirectory() as tmpdir:
        yml_path = os.path.join(tmpdir, "version.yml")
        with open(yml_path, "w") as f:
            f.write(YAML_WITH_VERSION)

        out_dir = os.path.join(tmpdir, "out")
        os.makedirs(out_dir, exist_ok=True)

        res = subprocess.run([libs_gen, yml_path, out_dir], capture_output=True, text=True)
        if res.returncode != 0:
            print("Failed vita-libs-gen on a yml with a root-level 'version' key:", res.stderr)
            sys.exit(1)

        assert "unknow tag 'version'" not in res.stderr, \
            f"Regression: root-level 'version' key hit the unknown-tag warning path again (#95): {res.stderr!r}"

        files = os.listdir(out_dir)
        assert len(files) > 0, "No output files generated from a yml with a 'version' key"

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
                m_dir = os.path.join(tmpdir, f"build_{label}")
                os.makedirs(m_dir, exist_ok=True)
                gen = subprocess.run([libs_gen, yml_path, m_dir], capture_output=True, text=True)
                assert gen.returncode == 0, gen.stderr

                res = subprocess.run(
                    [make_bin, "-C", m_dir, f"AS={fake_as}", f"AR={fake_ar}", f"RANLIB={fake_ranlib}", *extra],
                    capture_output=True, text=True,
                )
                assert res.returncode == 0, f"make ({label}) failed:\n{res.stdout}\n{res.stderr}"

                for arc_name, ext in (("libSceLibKernel_stub.a", "o"), ("libSceLibKernel_stub_weak.a", "wo")):
                    arc_path = os.path.join(m_dir, arc_name)
                    assert os.path.isfile(arc_path), f"missing {arc_path} ({label})"
                    members = open(arc_path).read().split()
                    assert f"SceLibKernel_SceLibKernel_sceKernelGetThreadId.{ext}" in members, members
                    assert f"SceLibKernel_SceLibKernel_SceKernelStackGuard.{ext}" in members, members

                clean = subprocess.run([make_bin, "-C", m_dir, "clean", *extra], capture_output=True, text=True)
                assert clean.returncode == 0, clean.stderr
                assert not os.path.exists(os.path.join(m_dir, "libSceLibKernel_stub.a"))
                assert not os.path.exists(os.path.join(m_dir, "clean-objs"))

    print("test_libs_gen: ALL TESTS PASSED")

if __name__ == "__main__":
    main()
