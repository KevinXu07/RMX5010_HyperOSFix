#!/usr/bin/env python3
"""补丁 services.jar：真我平台签名的 vendor 应用按平台签名授予签名权限（D61/D62）。

背景：真我 vendor 里的 CneApp（及 IWlanService、CACertService 等）靠真我平台签名拿到
CONNECTIVITY_USE_RESTRICTED_NETWORKS 等签名权限；移植后平台签名是小米的，这些权限丢失，
CneApp 无法为 IMS 申请网络 → IMS PDN 不是 Android 网络、CneApp 崩溃、视频通话拿不到
net handle。挪成 vendor/odm 特权应用无效（只给 vendorPrivileged 权限）。

本补丁：
  AppIdPermissionPolicy.shouldGrantPermissionBySignature(MutateStateScope, PackageState, Permission)
  改名为 shouldGrantPermissionBySignature$rmxOrig，再加一个同名包装方法：
  原方法为 false 时调用 com.android.server.pm.RmxVendorPlatformSig.allow(packageState, permission)
  （patches/vendor-sig/RmxVendorPlatformSig.java，由 scripts/build_services_vendor_sig.sh
  编成 patches/services-vendor-sig.dex，作为第三个参数加到 jar 的下一个空闲 classesN.dex）。
  与 Sense 1.61 VendorPlatformSigHooks 逻辑相同；Sense 检测到该类存在时跳过自己的钩子。

用法：
  python3 patch_services_vendor_sig.py <services.jar> <out.jar> <bridge.dex>
  需要 PATH 里有 baksmali / smali。已打过补丁的 jar 再跑会报错退出。
"""
import os
import subprocess
import sys
import tempfile
import zipfile

POLICY = "com/android/server/permission/access/permission/AppIdPermissionPolicy.smali"
CLS = "Lcom/android/server/permission/access/permission/AppIdPermissionPolicy;"
ARGS = ("Lcom/android/server/permission/access/MutateStateScope;"
        "Lcom/android/server/pm/pkg/PackageState;"
        "Lcom/android/server/permission/access/permission/Permission;")
NAME = "shouldGrantPermissionBySignature"
HEADER = ".method private final %s(%s)Z" % (NAME, ARGS)
BRIDGE = "Lcom/android/server/pm/RmxVendorPlatformSig;"

WRAPPER = """.method private final %(name)s(%(args)s)Z
    .registers 5

    invoke-direct {p0, p1, p2, p3}, %(cls)s->%(name)s$rmxOrig(%(args)s)Z

    move-result v0

    if-nez v0, :rmx_done

    invoke-static {p2, p3}, %(bridge)s->allow(Ljava/lang/Object;Ljava/lang/Object;)Z

    move-result v0

    :rmx_done
    return v0
.end method

""" % {"name": NAME, "args": ARGS, "cls": CLS, "bridge": BRIDGE}


def run(cmd):
    print("+", " ".join(cmd))
    subprocess.run(cmd, check=True)


def patch(s):
    if s.count(HEADER) != 1 or "$rmxOrig" in s:
        raise SystemExit("anchor not found or already patched: " + HEADER)
    renamed = HEADER.replace(NAME + "(", NAME + "$rmxOrig(")
    s = s.replace(HEADER, renamed)
    i = s.index(renamed)
    return s[:i] + WRAPPER + s[i:]


def main(src, out, extra_dex):
    work = tempfile.mkdtemp(prefix="services_vsig_")
    owner = None
    with zipfile.ZipFile(src) as z:
        dexes = sorted(n for n in z.namelist() if n.startswith("classes") and n.endswith(".dex"))
        for name in dexes:
            path = os.path.join(work, name)
            data = z.read(name)
            with open(path, "wb") as f:
                f.write(data)
            if CLS.encode() not in data:
                continue
            listing = set(subprocess.run(["baksmali", "list", "classes", path],
                                         check=True, capture_output=True, text=True).stdout.split())
            if CLS in listing:
                owner = name
    if owner is None:
        raise SystemExit("AppIdPermissionPolicy not found in " + src)
    print("patching", owner)
    smali_dir = os.path.join(work, owner + ".smali")
    run(["baksmali", "d", os.path.join(work, owner), "-o", smali_dir, "--api", "36"])
    p = os.path.join(smali_dir, POLICY)
    s = open(p, encoding="utf-8").read()
    open(p, "w", encoding="utf-8").write(patch(s))
    patched = os.path.join(work, owner + ".patched")
    run(["smali", "a", smali_dir, "-o", patched, "--api", "36"])

    with zipfile.ZipFile(src) as zin, zipfile.ZipFile(out, "w", zipfile.ZIP_DEFLATED) as zout:
        last = None
        for zi in zin.infolist():
            if zi.filename == owner:
                zi2 = zipfile.ZipInfo(zi.filename, zi.date_time)
                zi2.compress_type = zi.compress_type
                zi2.external_attr = zi.external_attr
                zi2.internal_attr = zi.internal_attr
                zi2.create_system = zi.create_system
                zout.writestr(zi2, open(patched, "rb").read())
            else:
                zout.writestr(zi, zin.read(zi.filename))
            last = zi
        # Next free classesN.dex; ART loads classes.dex, classes2.dex, ... in order.
        name = "classes%d.dex" % (len(dexes) + 1)
        if name in zin.namelist():
            raise SystemExit(name + " already exists")
        zi2 = zipfile.ZipInfo(name, last.date_time)
        zi2.compress_type = zin.getinfo(dexes[0]).compress_type
        zi2.external_attr = 0o100644 << 16
        zi2.create_system = last.create_system
        zout.writestr(zi2, open(extra_dex, "rb").read())
        print("added", name, "from", extra_dex)
    print("output", out, os.path.getsize(out))


if __name__ == "__main__":
    if len(sys.argv) != 4:
        raise SystemExit(__doc__)
    main(*sys.argv[1:])
