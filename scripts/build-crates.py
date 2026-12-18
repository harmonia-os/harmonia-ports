#!/usr/bin/env python3
"""Build a list of vendored Rust crates with plain rustc, in file order.

Each line of the plan names a crate: name, dir, version, edition, kind
(lib = target rlib, host = host rlib, proc-macro), features, cfgs, deps and
proc-macro deps ('-' for none). Target crates use --target; host crates and
proc macros are built for the build machine. Flags follow Soong's Rust rules.
"""
import argparse
import os
import subprocess
import sys

DEVICE_FLAGS = ['-C', 'panic=abort', '-C', 'relocation-model=pic',
                '-Z', 'tls-model=global-dynamic']
COMMON_FLAGS = ['-C', 'opt-level=3', '-C', 'overflow-checks=on',
                '-C', 'force-unwind-tables=yes', '-C', 'symbol-mangling-version=v0',
                '-C', 'debuginfo=0', '--cfg', 'soong', '--cap-lints', 'allow']


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--plan', required=True)
    ap.add_argument('--src', required=True, help='directory holding the crate dirs')
    ap.add_argument('--out', required=True)
    ap.add_argument('--target', required=True)
    ap.add_argument('--host-linker', required=True)
    a = ap.parse_args()

    rustc = os.environ.get('RUSTC', 'rustc')
    host_out = os.path.join(a.out, 'host')
    tgt_out = os.path.join(a.out, 'target')
    os.makedirs(host_out, exist_ok=True)
    os.makedirs(tgt_out, exist_ok=True)
    # RUSTC_BOOTSTRAP lets stable rustc take the -Z flags Soong passes.
    env = dict(os.environ, RUSTC_BOOTSTRAP='1')

    built = {}
    for line in open(a.plan):
        if not line.strip() or line.startswith('#'):
            continue
        name, d, ver, edition, kind, feats, cfgs, deps, macros = line.rstrip('\n').split('\t')
        split = lambda s: [] if s == '-' else s.split(',')
        cdir = os.path.join(a.src, d)
        root = os.path.join(cdir, 'src/lib.rs')
        host = kind != 'lib'
        out = host_out if host else tgt_out
        cmd = [rustc, '--crate-name', name, '--edition', edition, root,
               '--out-dir', out, '-L', 'dependency=' + out,
               # crates find the proc macros their deps were built with here
               '-L', 'dependency=' + host_out,
               '-C', 'metadata=' + name + '-' + ver,
               '--remap-path-prefix', os.path.abspath(a.src) + '=crates']
        cmd += COMMON_FLAGS
        if kind == 'proc-macro':
            cmd += ['--crate-type', 'proc-macro', '--extern', 'proc_macro',
                    '-C', 'linker=' + a.host_linker, '-C', 'prefer-dynamic']
        else:
            cmd += ['--crate-type', 'rlib']
        if not host:
            cmd += ['--target', a.target] + DEVICE_FLAGS
        for f in split(feats):
            cmd += ['--cfg', 'feature="%s"' % f]
        for c in split(cfgs):
            cmd += ['--cfg', c]
        for dep in split(deps) + split(macros):
            cmd += ['--extern', '%s=%s' % (dep, built[(dep, host or dep in split(macros))])]
        ext = {'proc-macro': '.so', 'host': '.rlib', 'lib': '.rlib'}[kind]
        envc = dict(env, CARGO_PKG_NAME=name.replace('_', '-'), CARGO_PKG_VERSION=ver,
                    CARGO_CRATE_NAME=name, CARGO_MANIFEST_DIR=cdir,
                    OUT_DIR=os.path.join(cdir, 'out'))
        for i, part in enumerate(['MAJOR', 'MINOR', 'PATCH']):
            envc['CARGO_PKG_VERSION_' + part] = ver.split('.')[i]
        print('  RUSTC', name, '(%s)' % kind, flush=True)
        subprocess.run(cmd, check=True, env=envc)
        built[(name, host)] = os.path.join(out, 'lib' + name + ext)
    return 0


if __name__ == '__main__':
    sys.exit(main())
