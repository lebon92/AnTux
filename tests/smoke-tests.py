#!/usr/bin/env python3
"""Checks of the setup without a device: syntax of all scripts, also of those inside the setup, ShellCheck (if it is
installed), the uninstaller's copy, the GNOME extension's description, leftovers of the old name, and smoke tests.

Usage: python3 tests/smoke-tests.py        (Linux, from any folder; tests/sandbox-tests.sh has the other tests)
"""
import json
import os
import re
import shutil
import subprocess
import tempfile

os.chdir(os.path.join(os.path.dirname(os.path.abspath(__file__)), ".."))
src = open("termux-linux-setup.sh", encoding="utf-8").read()
SCRIPTS = ["termux-linux-setup.sh", "uninstall-antux.sh", "tests/sandbox-tests.sh"] + sorted(
    "scripts/" + f for f in os.listdir("scripts") if f.endswith(".sh"))

# Scripts inside the setup: name, first line, last line
EMBEDDED = [
    ("proot-menu-sync.sh", "cat > ~/proot-menu-sync.sh << 'SYNCEOF'\n", "\nSYNCEOF\n"),
    ("display-profile.sh", "cat > ~/bin/display-profile.sh << 'DPPROFEOF'\n", "\nDPPROFEOF\n"),
    ("xfce-first-run.sh", "cat > ~/.config/xfce-first-run.sh << 'FREOF'\n", "\nFREOF\n"),
    ("uninstall-antux.sh (embedded)", "cat > ~/uninstall-antux.sh << 'UNINSTEOF'\n", "\nUNINSTEOF\n"),
    ("Ubuntu antux-workstation.sh", "cat > /etc/profile.d/antux-workstation.sh << 'PWSENV'\n", "\nPWSENV\n"),
    ("Ubuntu gpu-run", "cat > /usr/local/bin/gpu-run << 'PGPURUN'\n", "\nPGPURUN\n"),
    ("Ubuntu gpu-env.sh", "cat > /usr/local/lib/antux/gpu-env.sh << 'PGPUENV'\n", "\nPGPUENV\n"),
    ("Ubuntu mali-panvk", "cat > /usr/local/bin/mali-panvk << 'PMALIPANVK'\n", "\nPMALIPANVK\n"),
    ("termux-panvk", "cat > \"${TERMUX_PREFIX}/bin/termux-panvk\" << 'TPANVK'\n", "\nTPANVK\n"),
    ("antux-xfce4", "cat > \"${TERMUX_PREFIX}/bin/antux-xfce4\" << 'DDXFCE'\n", "\nDDXFCE\n"),
    ("antux-gnome", "cat > \"$tool\" << 'DDGNOME'\n", "\nDDGNOME\n"),
    ("antux-report", "cat > \"${TERMUX_PREFIX}/bin/antux-report\" << 'DDREPORT'\n", "\nDDREPORT\n"),
    ("Ubuntu xdg-open", "cat > /usr/local/bin/xdg-open << 'PXDGOPEN'\n", "\nPXDGOPEN\n"),
    ("Ubuntu antux-post-install-fix.sh", "cat > /usr/local/bin/antux-post-install-fix.sh << 'DDFIXEOF'\n", "\nDDFIXEOF\n"),
    ("Ubuntu citrix-selfservice", "cat > /usr/local/bin/citrix-selfservice << 'CSSEOF'\n", "\nCSSEOF\n"),
    ("Ubuntu citrix-wfica", "cat > /usr/local/bin/citrix-wfica << 'CWFEOF'\n", "\nCWFEOF\n"),
]

# ---- syntax, ShellCheck ----
shellcheck = shutil.which("shellcheck")
if not shellcheck:
    print("skip ShellCheck (not installed)")
for script in SCRIPTS:
    assert os.access(script, os.X_OK), f"Missing +x permission on {script}"
    subprocess.check_call(["bash", "-n", script])
    if shellcheck:
        level = "warning" if "/" in script else "error"
        subprocess.check_call([shellcheck, "-s", "bash", "-S", level, script])
    print(f"OK: {script}")
for name, start, end in EMBEDDED:
    i1 = src.index(start) + len(start)
    code = src[i1:src.index(end, i1)] + "\n"
    assert subprocess.run(["bash", "-n"], input=code, text=True).returncode == 0, f"Syntax check failed for {name}"
    # the uninstaller is checked above, the post-install fix only for syntax
    if shellcheck and "embedded" not in name and "post-install-fix" not in name:
        res = subprocess.run([shellcheck, "-s", "bash", "-S", "warning", "-"], input=code, text=True)
        assert res.returncode == 0, f"ShellCheck failed for {name}"
    print(f"OK: {name}")

# ---- the uninstaller and its copy inside the setup ----
start = "cat > ~/uninstall-antux.sh << 'UNINSTEOF'\n"
i1 = src.index(start) + len(start)
assert src[i1:src.index("\nUNINSTEOF\n", i1)] + "\n" == open("uninstall-antux.sh", encoding="utf-8").read(), \
    "uninstall-antux.sh and its copy in termux-linux-setup.sh differ"
print("OK: the uninstaller's copy")

# ---- the GNOME extension ----
meta = json.loads(re.search(r"""printf '(\{"uuid".*?\})\\n' > "\$ext/metadata.json\"""", src).group(1))
assert f"/extensions/{meta['uuid']}\"" in src and f"extensions enabled {meta['uuid']}" in src, "the extension's folder or start doesn't match its uuid"
print(f"OK: GNOME extension {meta['uuid']}")

# ---- JavaScript: GNOME's extension, its first scale on each screen, and the two small services ----
node = shutil.which("node")
scripts = [(n, re.search(e, src, re.S).group(1)) for n, e in (
    ("extension.js", r"""cat > "\$ext/extension.js" << 'E'\n(.*?)\nE\n"""),
    ("antux-gnome-power", r"""antux-gnome-power" << 'E'\n#![^\n]*\n(.*?)\nE\n"""),
    ("antux-gnome-permissions", r"""antux-gnome-permissions" << 'E'\n#![^\n]*\n(.*?)\nE\n"""))]
if node:
    for name, code in scripts:
        res = subprocess.run([node, "--input-type=module", "--check"], input=code, text=True, capture_output=True)
        assert res.returncode == 0, f"{name}: {res.stderr}"
        print(f"OK: {name}")
    functions = "".join(re.findall(r"^function (?:isPhoneScreen|firstScale)\(.*?^}\n", scripts[0][1], re.S | re.M))
    screens = {"2960x1848 tablet": 2, "1848x2960": 2, "1968x2184 Fold": 2, "1080x2520 phone": 2, "2520x1080": 2, "1080x2400 phone": 2,
               "2400x1080": 2, "1920x1080 monitor": 1, "2560x1440": 1, "3840x2160": 1.5, "2560x1080 ultrawide": 1, "2560x1010": 1, "3440x1440": 1.5}
    for screen, scale in screens.items():
        size = screen.split()[0].replace("x", ",")
        got = subprocess.check_output([node, "-e", functions + f"console.log(firstScale({size}))"], text=True).strip()
        assert float(got) == scale, f"GNOME's first scale on {screen}: {got} instead of {scale}"
    print("OK: GNOME's first scale on 13 screens")
else:
    print("skip JavaScript (node is not installed)")

# ---- the old name, only where it is meant ----
ALLOWED = {
    "termux-linux-setup.sh": "check_old_install",  # only inside this function
    "tests/sandbox-tests.sh": None, "tests/smoke-tests.py": None,
    "README.md": None, "NOTICE.md": None, "THIRD_PARTY_NOTICES.md": None, "CHANGELOG.md": None,
    "docs/changelog-before-antux.md": None,
}
for folder, dirs, files in os.walk("."):
    dirs[:] = [d for d in dirs if d != ".git"]
    for f in files:
        path = os.path.relpath(os.path.join(folder, f), ".")
        assert "droiddesk" not in path.lower(), f"old name in the file name {path}"
        text = open(path, encoding="utf-8", errors="replace").read()
        if path in ALLOWED:
            if not ALLOWED[path]:
                continue
            text = re.sub(r"\n# AnTux was called [^\n]*\n" + ALLOWED[path] + r"\(\) \{\n.*?\n\}\n", "\n", text, flags=re.S)
        assert "droiddesk" not in text.lower(), f"old name in {path}"
print("OK: no leftovers of the old name")

# ---- smoke tests ----
assert src.rstrip().endswith('main "$@"')
tmp = tempfile.mkdtemp()
try:
    lib = os.path.join(tmp, "lib.sh")
    open(lib, "w").write(src.rstrip()[:-len('main "$@"')])

    # 1. --help does not create antux-setup.log
    h_help = tempfile.mkdtemp(dir=tmp)
    env_h = os.environ.copy()
    env_h["HOME"] = h_help
    env_h["TMPDIR"] = h_help
    out = subprocess.check_output(["bash", "termux-linux-setup.sh", "--help"], env=env_h, text=True)
    assert "--uninstall" in out and "DESKTOP_ENV" in out
    assert not os.path.exists(os.path.join(h_help, "antux-setup.log"))

    # 2. DESKTOP_ENV: XFCE4 by default, GNOME only when asked for
    for val, expected in [(None, "XFCE4"), ("xfce4", "XFCE4"), ("XFCE", "XFCE4"), ("1", "XFCE4"), ("2", "GNOME"), ("gnome", "GNOME"), ("other", "XFCE4")]:
        env = env_h.copy()
        env.pop("DESKTOP_ENV", None)
        if val is not None:
            env["DESKTOP_ENV"] = val
        res = subprocess.check_output(
            ["bash", "-c", f'source "{lib}"; select_desktop >/dev/null; echo "$DE_NAME"'],
            env=env, stdin=subprocess.DEVNULL, text=True
        ).strip()
        assert res == expected, f"{val!r} -> {res!r}"

    # 3. step_theme + xfce-first-run.sh shared CSS helper
    th = tempfile.mkdtemp(dir=tmp)
    fb = os.path.join(th, "bin")
    os.makedirs(fb)
    open(os.path.join(fb, "sleep"), "w").write("#!/bin/sh\nexit 0\n")
    open(os.path.join(fb, "xrandr"), "w").write("#!/bin/sh\necho 'builtin connected primary 2184x1968+0+0'\n")
    for c in ["xfconf-query", "xfce4-panel", "xfdesktop", "setxkbmap"]:
        open(os.path.join(fb, c), "w").write("#!/bin/sh\nexit 0\n")
    for c in os.listdir(fb):
        os.chmod(os.path.join(fb, c), 0o755)
    env_t = os.environ.copy()
    env_t["HOME"] = th
    env_t["TMPDIR"] = th
    env_t["PATH"] = fb + ":" + env_t["PATH"]
    subprocess.check_call(
        ["bash", "-c", f'source "{lib}"; UI_PROFILE="phone"; GPU_DRIVER="mali_virgl"; XFCE_DPI="144"; step_theme >/dev/null'],
        env=env_t, stdin=subprocess.DEVNULL
    )
    css_before = open(os.path.join(th, ".config/gtk-3.0/gtk.css")).read()
    assert "profile: phone" in css_before
    subprocess.check_call(["bash", os.path.join(th, ".config/xfce-first-run.sh")], env=env_t)
    css_after = open(os.path.join(th, ".config/gtk-3.0/gtk.css")).read()
    assert "profile: tablet, live: 2184x1968" in css_after

    # 4. mali-panvk, gpu-env.sh, gpu-run, and xdg-open unit tests
    def embedded(start, end):
        i1 = src.index(start) + len(start)
        return src[i1:src.index(end, i1)] + "\n"
    gdir = tempfile.mkdtemp(dir=tmp)
    genv = os.path.join(gdir, "gpu-env.sh")
    grun = os.path.join(gdir, "gpu-run")
    tool = os.path.join(gdir, "mali-panvk")
    open(genv, "w").write(embedded("cat > /usr/local/lib/antux/gpu-env.sh << 'PGPUENV'\n", "\nPGPUENV\n"))
    open(grun, "w").write(embedded("cat > /usr/local/bin/gpu-run << 'PGPURUN'\n", "\nPGPURUN\n"))
    open(tool, "w").write(embedded("cat > /usr/local/bin/mali-panvk << 'PMALIPANVK'\n", "\nPMALIPANVK\n"))
    os.chmod(grun, 0o755)
    os.chmod(tool, 0o755)

    env_g = os.environ.copy()
    for k in [
        "VK_DRIVER_FILES", "VK_ICD_FILENAMES", "MESA_LOADER_DRIVER_OVERRIDE",
        "GALLIUM_DRIVER", "LIBGL_ALWAYS_SOFTWARE", "ANTUX_GPU",
        "ANTUX_GPU_ACTIVE", "VTEST_SOCKET_NAME", "MESA_GL_VERSION_OVERRIDE",
        "MESA_GLES_VERSION_OVERRIDE", "LD_PRELOAD",
    ]:
        env_g.pop(k, None)
    env_g["ANTUX_PANVK_DIR"] = os.path.join(gdir, "driver")
    env_g["ANTUX_GPU_ENV"] = genv

    # Default: software rendering when disabled/uninstalled, and XDG_RUNTIME_DIR + AppImage + UTF-8 locale initialized
    out = subprocess.check_output(
        ["bash", "-c", 'unset XDG_RUNTIME_DIR APPIMAGE_EXTRACT_AND_RUN; export LANG=C; . "$1"; echo "$ANTUX_GPU_ACTIVE|$GALLIUM_DRIVER|${VK_DRIVER_FILES:-none}|${XDG_RUNTIME_DIR:+set}|${APPIMAGE_EXTRACT_AND_RUN:-unset}|$LANG"', "_", genv],
        env=env_g, text=True).strip()
    assert out == "software|llvmpipe|none|set|1|C.UTF-8", f"Unexpected default GPU settings: {out!r}"
    assert "disabled" in subprocess.check_output(["bash", tool, "status"], env=env_g, text=True)

    # Default ANTUX_MALI_PANVK is auto (auto-enables on MediaTek Mali)
    out_auto = subprocess.check_output(
        ["bash", "-c", f'unset ANTUX_MALI_PANVK; source "{lib}"; echo "$ANTUX_MALI_PANVK"'],
        env=env_h, stdin=subprocess.DEVNULL, text=True
    ).strip()
    assert out_auto == "auto", f"Expected ANTUX_MALI_PANVK=auto, got {out_auto!r}"

    # Trailing slash in ANTUX_PANVK_DIR is normalized cleanly
    env_slash = env_g.copy()
    env_slash["ANTUX_PANVK_DIR"] = os.path.join(gdir, "driver") + "/"
    assert "disabled" in subprocess.check_output(["bash", tool, "status"], env=env_slash, text=True)

    # Leaving a VirGL env via gpu-env.sh scrubs VirGL variables and virgl-hidden-window-fix preload
    env_v = env_g.copy()
    env_v["VTEST_SOCKET_NAME"] = "/tmp/.virgl_test"
    env_v["MESA_GL_VERSION_OVERRIDE"] = "4.3COMPAT"
    env_v["LD_PRELOAD"] = "/usr/local/lib/antux/virgl-hidden-window-fix.so:/tmp/other.so"
    out = subprocess.check_output(
        ["bash", "-c", '. "$1"; echo "${VTEST_SOCKET_NAME:-none}|${MESA_GL_VERSION_OVERRIDE:-none}|${LD_PRELOAD:-none}"', "_", genv],
        env=env_v, text=True).strip()
    assert out == "none|none|/tmp/other.so", f"VirGL env leaked through gpu-env.sh: {out!r}"

    # gpu-run with ANTUX_GPU=software always forces software even if panvk env was set
    env_sw = env_g.copy()
    env_sw["ANTUX_GPU"] = "software"
    env_sw["VK_DRIVER_FILES"] = "/fake/icd.json"
    env_sw["GALLIUM_DRIVER"] = "zink"
    out = subprocess.check_output(
        ["bash", grun, "bash", "-c", 'echo "$ANTUX_GPU_ACTIVE|$GALLIUM_DRIVER|${VK_DRIVER_FILES:-none}"'],
        env=env_sw, text=True).strip()
    assert out == "software|llvmpipe|none", f"ANTUX_GPU=software failed in gpu-run: {out!r}"

    # gpu-run with explicit ANTUX_GPU=panvk fails clearly instead of silent fallback when missing
    env_pk = env_g.copy()
    env_pk["ANTUX_GPU"] = "panvk"
    res_pk = subprocess.run(["bash", grun, "true"], env=env_pk, capture_output=True, text=True)
    assert res_pk.returncode != 0 and "not available" in res_pk.stderr, f"Expected explicit panvk error, got {res_pk.returncode} / {res_pk.stderr!r}"

    # gpu-env.sh with ANTUX_GPU=virgl never activates panvk
    env_vg = env_g.copy()
    env_vg["ANTUX_GPU"] = "virgl"
    out = subprocess.check_output(
        ["bash", "-c", f'. "{genv}"; echo "$ANTUX_GPU_ACTIVE|$GALLIUM_DRIVER"'],
        env=env_vg, text=True).strip()
    assert out == "software|llvmpipe", f"ANTUX_GPU=virgl unexpectedly activated panvk: {out!r}"

    if not os.path.exists("/dev/mali0"):
        assert subprocess.run(["bash", tool, "enable"], env=env_g, capture_output=True).returncode != 0
        assert not os.path.exists(env_g["ANTUX_PANVK_DIR"])

    print("OK: all smoke tests passed")
finally:
    shutil.rmtree(tmp, ignore_errors=True)
