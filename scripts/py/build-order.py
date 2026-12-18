import os
import re
import sys

FIELDS = ("pkgname", "depends", "makedepends")


def read(path):
    vals = {}
    with open(path) as f:
        text = f.read()
    for key in FIELDS:
        m = re.search(r'^%s="?([^"\n]*)"?' % key, text, re.M)
        vals[key] = m.group(1).split() if m else []
    return vals


def main():
    root = sys.argv[1]
    ports = {}
    dirs = [os.path.join(repo, name) for repo in ("system", "main")
            for name in sorted(os.listdir(os.path.join(root, repo)))]
    # Device trees fetched into device/<vendor>/<device>.
    devices = os.path.join(root, "device")
    if os.path.isdir(devices):
        dirs += [os.path.join("device", v, d) for v in sorted(os.listdir(devices))
                 if os.path.isdir(os.path.join(devices, v))
                 for d in sorted(os.listdir(os.path.join(devices, v)))]
    for path in dirs:
        apkbuild = os.path.join(root, path, "APKBUILD")
        if os.path.isfile(apkbuild):
            v = read(apkbuild)
            ports[v["pkgname"][0]] = (path, v["depends"] + v["makedepends"])
    implicit = ["bionic", "libcxx"]
    done, out = set(), []

    def visit(pkg, stack):
        if pkg in done or pkg not in ports:
            return
        if pkg in stack:
            sys.exit("dependency cycle: " + " -> ".join(stack + [pkg]))
        deps = ports[pkg][1]
        if pkg not in implicit + ["bionic-rust"]:
            deps = implicit + deps
        for dep in deps:
            visit(dep, stack + [pkg])
        done.add(pkg)
        out.append(ports[pkg][0])

    targets = sys.argv[2:] or sorted(ports)
    for pkg in targets:
        visit(pkg, [])
    print("\n".join(out))


if __name__ == "__main__":
    main()
