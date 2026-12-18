import argparse
import importlib.util
import os
import re
import sys

HERE = os.path.dirname(os.path.abspath(__file__))
spec = importlib.util.spec_from_file_location('bpf', os.path.join(HERE, 'bp-flatten.py'))
bpf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bpf)

SCAN = ('bionic', 'bootable/recovery', 'build/soong', 'build/make', 'external', 'frameworks/native', 'hardware',
        'packages/modules', 'system', 'prebuilts/clang/host/linux-x86')
NAME = re.compile(r'^\s*name:\s*"([^"]+)"', re.M)


def index(top):
    idx = {}
    for d in SCAN:
        for root, dirs, files in os.walk(os.path.join(top, d)):
            dirs[:] = [x for x in dirs if not x.startswith('.') and x not in ('tests', 'test')]
            for bp in sorted(x for x in files if x.endswith('.bp')):
                p = os.path.join(root, bp)
                with open(p, errors='replace') as f:
                    for n in NAME.findall(f.read()):
                        idx.setdefault(n, os.path.relpath(p, top))
    return idx


def walk(top, bps, roots, cfg, sysroot, static=False):
    bpf.MISSING_DEFAULTS.clear()
    _, mods = bpf.flatten(top, bps, roots[0], cfg, cfg.link)
    seen, missing, shared = set(), set(), set()

    def go(n, link):
        n = n.split(':')[-1]
        if n in seen or n in sysroot:
            return
        seen.add(n)
        if n not in mods:
            missing.add(n)
            return
        res, _ = bpf.flatten(top, bps, n, cfg, link)
        for d in res.get('whole_static_libs', []) + res.get('static_libs', []):
            go(d, 'static')
        for d in res.get('header_libs', []) + res.get('generated_headers', []) + \
                res.get('generated_sources', []):
            go(d, 'static')
        for d in res.get('shared_libs', []):
            if d.split(':')[-1] in sysroot:
                continue
            if static:
                go(d, 'static')
            else:
                shared.add(d)
    for r in roots:
        go(r, cfg.link)
    return missing | bpf.MISSING_DEFAULTS, shared


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--top', required=True)
    ap.add_argument('--arch', default='x86_64')
    ap.add_argument('--flag', action='append', default=[])
    ap.add_argument('--bp', action='append', default=[])
    ap.add_argument('--sysroot-lib', action='append', default=[])
    ap.add_argument('--static', action='store_true')
    ap.add_argument('roots', nargs='+')
    a = ap.parse_args()
    flags = {}
    for f in a.flag:
        k, v = f.split('=', 1)
        flags[k] = {'true': True, 'false': False}.get(v, v)
    cfg = bpf.Config(a.arch, 'static', flags)
    bpf.QUIET = True
    idx = index(a.top)
    bps = list(a.bp)
    unresolved = set()
    while True:
        missing, shared = walk(a.top, bps, a.roots, cfg, set(a.sysroot_lib), a.static)
        add = sorted({idx[m] for m in missing if m in idx} - set(bps))
        if not add:
            unresolved = missing
            break
        bps += add
    for b in bps:
        print('--bp', b)
    print('# unresolved:', ' '.join(sorted(unresolved)), file=sys.stderr)
    print('# shared deps:', ' '.join(sorted(shared)), file=sys.stderr)


if __name__ == '__main__':
    main()
