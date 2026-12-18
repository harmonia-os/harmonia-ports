#!/usr/bin/env python3
"""Generate a meson.build from Android.bp cc modules, for one architecture.

A porting tool: run once by a maintainer, the output is committed with the
port and nothing at package build time depends on this script or on Soong.

    bp-to-meson.py --top TREE --arch x86_64 --bp a/Android.bp ... \
        --shared libc --shared libm --object crtbegin_so > meson.build

Sources and include paths in the output are relative to TREE's layout, so the
port unpacks its sources into the same directory names.
"""
import argparse
import importlib.util
import os
import re
import shlex
import sys

spec = importlib.util.spec_from_file_location(
    'bpflatten', os.path.join(os.path.dirname(os.path.abspath(__file__)), 'bp-flatten.py'))
bpf = importlib.util.module_from_spec(spec)
spec.loader.exec_module(bpf)

DEFAULT_C_STD = 'gnu23'      # build/soong/cc/config/global.go
DEFAULT_CPP_STD = 'gnu++20'
ALWAYS_HEADERS = ['libc_headers']

# build/soong/cc/config/global.go: flags around each module's own cflags.
# (Flags also used by other ports live in scripts/meson/android-platform-*.ini.)
GLOBAL_CFLAGS = ['-Wall', '-Wextra', '-Wpointer-arith', '-Wunguarded-availability',
    '-Werror=bool-operation', '-Werror=date-time', '-Werror=format-security',
    '-Werror=int-conversion', '-Werror=multichar', '-Werror=pragma-pack',
    '-Werror=pragma-pack-suspicious-include', '-Werror=sizeof-array-div',
    '-Werror=sizeof-pointer-memaccess', '-Werror=string-plus-int',
    '-Werror=unreachable-code-loop-increment', '-Wno-error=deprecated-declarations',
    '-Wno-c99-designator', '-Wno-gnu-folding-constant', '-Wno-inconsistent-missing-override',
    '-Wno-error=reorder-init-list', '-Wno-reorder-init-list',
    '-Werror=non-virtual-dtor', '-Werror=address', '-Werror=sequence-point',
    '-Werror=implicit-function-declaration']
GLOBAL_CPPFLAGS = ['-Wimplicit-fallthrough', '-Wno-gnu-include-next']
GLOBAL_ASFLAGS = ['-D__ASSEMBLY__']
NO_OVERRIDE_CFLAGS = ['-Werror=address-of-temporary', '-Werror=dangling',
    '-Werror=format-insufficient-args', '-Werror=fortify-source',
    '-Werror=incompatible-function-pointer-types', '-Werror=int-in-bool-context',
    '-Werror=int-to-pointer-cast', '-Werror=null-dereference', '-Werror=return-type',
    '-Werror=xor-used-as-pow', '-Wno-missing-field-initializers', '-Wno-packed-non-pod',
    '-Wno-error=tautological-constant-compare', '-Wno-implicit-int-float-conversion',
    '-Wno-tautological-overlap-compare', '-Wno-deprecated-copy',
    '-Wno-zero-as-null-pointer-constant', '-Wno-deprecated-anon-enum-enum-conversion',
    '-Wno-deprecated-enum-enum-conversion', '-Wno-error=pessimizing-move',
    '-Wno-non-c-typedef-for-linkage', '-Wno-align-mismatch',
    '-Wno-error=unused-but-set-parameter', '-Wno-error=deprecated',
    '-Wno-error=invalid-offsetof', '-Wno-nontrivial-memcall', '-Wno-invalid-specialization',
    '-Wno-unterminated-string-initialization', '-Wno-implicit-int-conversion-on-negation',
    '-Wno-default-const-init-field-unsafe', '-Wno-default-const-init-var-unsafe',
    '-Wno-preferred-type-bitfield-enum-conversion', '-Wno-implicit-enum-enum-cast',
    '-Wno-character-conversion', '-Wno-error=uninitialized-const-pointer',
    '-Wno-incompatible-pointer-types', '-Wno-c2y-extensions', '-Wno-vla-cxx-extension',
    '-Wno-cast-function-type-mismatch', '-Wno-error=unused-but-set-variable']
EXTERNAL_CFLAGS = ['-Wno-enum-compare', '-Wno-enum-compare-switch',
    '-Wno-null-pointer-arithmetic', '-Wno-null-pointer-subtraction',
    '-Wno-string-concatenation', '-Wno-deprecated-non-prototype', '-Wno-unused',
    '-Wno-unused-but-set-variable', '-Wno-deprecated', '-Wno-tautological-constant-compare']
NO_OVERRIDE_EXTERNAL_CFLAGS = ['-Wno-format-insufficient-args', '-Wno-misleading-indentation',
    '-Wno-unused', '-Wno-unused-parameter', '-Wno-unused-but-set-parameter',
    '-Wno-unused-variable', '-Wno-unqualified-std-cast-call', '-Wno-array-parameter',
    '-Wno-gnu-offsetof-extensions', '-Wno-pessimizing-move', '-Wno-pointer-to-int-cast']


def ident(name):
    return re.sub(r'[^A-Za-z0-9_]', '_', name)


def q(s):
    return "'" + s.replace('\\', '\\\\').replace("'", "\\'") + "'"


def qlist(items, indent='    '):
    if not items:
        return '[]'
    return '[\n' + ''.join('%s  %s,\n' % (indent, q(x)) for x in items) + indent + ']'


class Gen:
    def __init__(self, top, bpfiles, cfg):
        self.top, self.bpfiles, self.cfg = top, bpfiles, cfg
        _, self.mods = bpf.flatten(top, bpfiles, next(iter(self._names())), cfg, 'static')
        self.cache = {}
        self.out = []
        self.done = set()
        self.gens = {}

    def _names(self):
        for bp in self.bpfiles:
            for t, p in bpf.Parser(bpf.tokenize(open(os.path.join(self.top, bp)).read()), {}).file():
                if isinstance(p.get('name'), str) and t.startswith('cc_'):
                    yield p['name']

    def flat(self, name, link):
        key = (name, link)
        if key not in self.cache:
            self.cache[key], _ = bpf.flatten(self.top, self.bpfiles, name, self.cfg, link)
        return self.cache[key]

    # ------------------------------------------------------------ headers

    def exports(self, name, seen=None):
        """Include dirs a module exports to its dependents: (normal, system)."""
        seen = seen if seen is not None else set()
        name = name.split(':')[-1]
        if name in seen or name not in self.mods:
            return [], []
        seen.add(name)
        m = self.flat(name, 'static')
        norm = list(m.get('export_include_dirs', []))
        sysd = bpf.expand_globs(self.top, [], []) or []
        sysd = [os.path.normpath(os.path.join(self.mods[name][1], d))
                for d in m.get('export_system_include_dirs', [])]
        for key in ('export_header_lib_headers', 'export_static_lib_headers',
                    'export_shared_lib_headers'):
            for dep in m.get(key, []):
                n, s = self.exports(dep, seen)
                norm += n
                sysd += s
        # whole_static_libs re-export their headers
        for dep in m.get('whole_static_libs', []):
            n, s = self.exports(dep, seen)
            norm += n
            sysd += s
        return norm, sysd

    def includes(self, m):
        norm = list(m.get('export_include_dirs', [])) + list(m.get('include_dirs', []))
        sysd = []
        deps = (m.get('header_libs', []) + m.get('static_libs', []) +
                m.get('whole_static_libs', []) + m.get('shared_libs', []) + ALWAYS_HEADERS)
        for dep in deps:
            n, s = self.exports(dep)
            norm += n
            sysd += s
        for g in m.get('generated_headers', []):
            self.genrule(g)
        dedup = lambda l: list(dict.fromkeys(os.path.normpath(x) for x in l))
        sysd = dedup(sysd)
        return [x for x in dedup(norm) if x not in sysd], sysd

    # ------------------------------------------------------------ genrules

    def genrule(self, name):
        if name in self.gens:
            return self.gens[name]
        mtype, d, p = self.mods[name]
        if mtype not in ('genrule', 'cc_genrule'):
            raise SystemExit('%s: not a genrule (%s)' % (name, mtype))
        srcs = bpf.expand_globs(self.top, [os.path.normpath(os.path.join(d, s))
                                           if not s.startswith(':') else s
                                           for s in p.get('srcs', [])], [])
        inputs = []
        for s in srcs:
            if s.startswith(':'):
                ref = s[1:]
                fm = self.mods[ref]
                inputs += [os.path.normpath(os.path.join(fm[1], x)) for x in fm[2]['srcs']]
            else:
                inputs.append(s)
        cmd = p['cmd']
        capture = False
        if re.search(r'>\s*\$\(out\)\s*$', cmd):
            capture = True
            cmd = re.sub(r'>\s*\$\(out\)\s*$', '', cmd)
        args = []
        cmd = re.sub(r'\$\(location ([^)]+)\)', r'@LOCATION:\1@', cmd)
        for tok in shlex.split(cmd):
            m = re.fullmatch(r'@LOCATION:([^@]+)@', tok)
            if m:
                tool = self.mods[m.group(1)]
                main = tool[2].get('main') or tool[2]['srcs'][0]
                args += ['python3', '@TOOL@' + os.path.normpath(os.path.join(tool[1], main))]
            elif tok == '$(in)':
                args += ['@INPUT@']
            elif tok == '$(out)':
                args += ['@OUTPUT@']
            else:
                args.append(tok)
        var = 'gen_' + ident(name)
        cmdl = '[' + ', '.join("files(%s)" % q(x[6:]) if x.startswith('@TOOL@') else q(x)
                               for x in args) + ']'
        self.out.append('%s = custom_target(%s,\n  input: %s,\n  output: %s,\n  command: %s,%s)\n' % (
            var, q(name), qlist(inputs, '  '), q(p['out'][0]), cmdl,
            '\n  capture: true,' if capture else ''))
        self.gens[name] = var
        return var

    # ------------------------------------------------------------ modules

    def static(self, name):
        """Emit one static_library per Soong cc module; returns var or None."""
        var = 'lib_' + ident(name)
        name = name.split(':')[-1]
        var = 'lib_' + ident(name)
        if name not in self.mods or not self.mods[name][0].startswith('cc_') \
                or name in self.externals_wanted:
            # Not a cc module here (Rust, prebuilt, ...): the hand-written part
            # of the port provides it as ext_<name>.
            self.externals.add(name)
            return None
        if name in self.done:
            return var
        self.done.add(name)
        m = self.flat(name, 'static')
        whole = [v for v in (self.static(x) for x in m.get('whole_static_libs', [])) if v]
        self.static_lib_body(var, name, m, whole)
        return var

    emitted = set()
    externals = set()
    externals_wanted = set()

    def sources(self, m):
        srcs = []
        for s in m.get('srcs', []):
            if s.startswith('gen:'):
                srcs.append(self.genrule(s[4:]))
            else:
                srcs.append(s)
        return srcs

    def args(self, m, includes):
        inc = []
        cstd = m.get('c_std', DEFAULT_C_STD)
        cppstd = m.get('cpp_std', DEFAULT_CPP_STD)
        if cstd == 'experimental':
            cstd = 'gnu2y'
        if cppstd == 'experimental':
            cppstd = 'gnu++2b'
        m = dict(m)
        for k in ('cflags', 'conlyflags', 'cppflags', 'asflags'):
            # a flag string may hold several arguments ("-include foo.h")
            m[k] = [a for f in m.get(k, []) for a in f.split()]
        ext = m.get('_dir', '').startswith(('external/', 'vendor/', 'hardware/'))
        pre = GLOBAL_CFLAGS + (EXTERNAL_CFLAGS if ext else [])
        post = NO_OVERRIDE_CFLAGS + (NO_OVERRIDE_EXTERNAL_CFLAGS if ext else [])
        c = ['-std=' + cstd] + pre + m.get('cflags', []) + m.get('conlyflags', []) + post
        cpp = (['-std=' + cppstd] + pre + GLOBAL_CPPFLAGS + m.get('cflags', []) +
               m.get('cppflags', []) + post)
        if m.get('stl') == 'none':
            cpp.append('-nostdinc++')
        asm = GLOBAL_ASFLAGS + m.get('asflags', [])
        return c, cpp, asm

    def static_lib_body(self, var, name, m, whole):
        srcs = self.sources(m)
        norm, sysd = self.includes(m)
        # Soong's include_build_directory (default true): the module's own dir
        if m.get('include_build_directory', True) and m.get('_dir'):
            norm = norm + [m['_dir']] if m['_dir'] not in norm else norm
        c, cpp, asm = self.args(m, None)
        incs = '[include_directories(%s), include_directories(%s, is_system: true)]' % (
            qlist(norm, '  '), qlist(sysd, '  '))
        gens = [s for s in srcs if s.startswith('gen_')]
        files = [s for s in srcs if not s.startswith('gen_')]
        csrc = [s for s in files if not s.endswith('.S')]
        ssrc = [s for s in files if s.endswith('.S')]
        gen_s = [g for g in gens if self.gen_out(g).endswith('.S')]
        gen_c = [g for g in gens if g not in gen_s]
        hdrs = [self.gens[h] for h in m.get('generated_headers', [])]
        parts = []
        if ssrc or gen_s:
            # .S files get asflags only, as in Soong
            self.out.append('%s_asm = static_library(%s,\n  %s,%s\n  c_args: %s,\n'
                            '  include_directories: %s,\n  pic: true)\n' % (
                var, q(name + '_asm'), qlist(ssrc, '  '),
                ('\n  ' + ', '.join(gen_s) + ',') if gen_s else '', qlist(asm, '  '), incs))
            parts.append(var + '_asm')
        self.out.append('%s = static_library(%s,\n  %s,%s%s\n  c_args: %s,\n  cpp_args: %s,\n'
                        '  include_directories: %s,\n  link_whole: [%s],\n  pic: true)\n' % (
            var, q(name), qlist(csrc, '  '),
            ('\n  ' + ', '.join(gen_c) + ',') if gen_c else '',
            ('\n  ' + ', '.join(hdrs) + ',') if hdrs else '',
            qlist(c, '  '), qlist(cpp, '  '), incs, ', '.join(parts + whole)))
        self.emitted.add(var)

    def gen_out(self, var):
        name = [k for k, v in self.gens.items() if v == var][0]
        return self.mods[name][2]['out'][0]

    def is_ext(self, name):
        return (name not in self.mods or not self.mods[name][0].startswith('cc_')
                or name in self.externals_wanted)

    def ext_closure(self, name, link, whole, seen):
        """Externals reached through static deps: [(ext var, whole)]."""
        out = []
        m = self.flat(name, link)
        for key, w in (('whole_static_libs', True), ('static_libs', False)):
            for d in m.get(key, []):
                d = d.split(':')[-1]
                if d in seen:
                    continue
                seen.add(d)
                if self.is_ext(d):
                    # archives the port provides (Rust) are linked as needed
                    out.append(('ext_' + ident(d), w and whole and d not in self.externals_wanted))
                else:
                    out += self.ext_closure(d, 'static', w and whole, seen)
        return out

    def shared(self, name):
        m = self.flat(name, 'shared')
        var = 'so_' + ident(name)
        whole = [v for v in (self.static(x) for x in m.get('whole_static_libs', [])) if v]
        static = [v for v in (self.static(x) for x in m.get('static_libs', [])) if v]
        self.static_lib_body(var + '_objs', name + '_objs', m, whole)
        link = ["'-nostdlib'"] + [q(a) for x in m.get('ldflags', []) for a in x.split()]
        deps = []
        vs = m.get('version_script')
        if vs:
            if vs.startswith('gen:'):
                g = self.genrule(vs[4:])
                link.append("'-Wl,--version-script=' + %s.full_path()" % g)
                deps.append(g)
            else:
                link.append("'-Wl,--version-script=' + meson.current_source_dir() / %s" % q(vs))
                deps.append('files(%s)' % q(vs))
        sysl = m.get('system_shared_libs')
        if sysl is None:
            sysl = ['libc', 'libm', 'libdl']
        shared = ['so_' + ident(x) for x in m.get('shared_libs', []) + sysl if x != name]
        objs = []
        if not m.get('nocrt'):
            objs = ['obj_crtbegin_so', 'obj_crtend_so']
        # Externals (prebuilt / Rust archives) are linked by path
        for ext, whole in self.ext_closure(name, 'shared', True, set()):
            if whole:
                link += ["'-Wl,--whole-archive'", ext, "'-Wl,--no-whole-archive'"]
            else:
                link.append(ext)
        # Soong links compiler-rt builtins into every device module
        link.append('ext_libclang_rt_builtins')
        self.externals.add('libclang_rt.builtins')
        pfx, base = ('lib', name[3:]) if name.startswith('lib') else ('', name)
        self.out.append(
            '%s = shared_library(%s,\n  objects: [%s],\n  link_whole: [%s_objs],\n'
            '  link_with: [%s],\n  link_args: [%s],\n  link_depends: [%s],\n'
            '  name_prefix: %s,\n  install: true)\n' % (
                var, q(base), ', '.join(objs), var, ', '.join(static + shared),
                ', '.join(link), ', '.join(deps), q(pfx)))
        return var

    def obj(self, name):
        var = 'obj_' + ident(name)
        if var in self.emitted:
            return var
        self.emitted.add(var)
        m = self.flat(name, 'static')
        objs = [self.obj(o) for o in m.get('objs', [])]
        self.static_lib_body(var + '_lib', name, m, [])
        self.out.append('%s = custom_target(%s,\n  input: [%s_lib%s],\n  output: %s,\n'
                        "  command: [ld_r, '-r', '-o', '@OUTPUT@', '--whole-archive', '@INPUT@'],\n  build_by_default: true)\n" % (
            var, q(name + '.o'), var, ''.join(', ' + o for o in objs), q(name + '.o')))
        return var


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--top', required=True)
    ap.add_argument('--arch', default='x86_64')
    ap.add_argument('--flag', action='append', default=[])
    ap.add_argument('--bp', action='append', required=True)
    ap.add_argument('--shared', action='append', default=[])
    ap.add_argument('--static', action='append', default=[])
    ap.add_argument('--object', action='append', default=[])
    ap.add_argument('--external', action='append', default=[],
                    help='treat this module as provided by the port (ext_NAME)')
    a = ap.parse_args()
    flags = {}
    for f in a.flag:
        k, v = f.split('=', 1)
        flags[k] = {'true': True, 'false': False}.get(v, v)
    g = Gen(a.top, a.bp, bpf.Config(a.arch, 'static', flags))
    for o in a.object:
        g.obj(o)
    for s in a.static:
        g.static(s)
    g.externals_wanted.update(a.external)
    for s in a.shared:
        g.shared(s)
    print('# Generated by scripts/bp-to-meson.py from Android.bp (%s); do not edit.' % a.arch)
    print('# Provided by the hand-written meson.build: %s\n' % ', '.join(
        'ext_' + ident(x) for x in sorted(g.externals)))
    print('\n'.join(g.out))


if __name__ == '__main__':
    main()
