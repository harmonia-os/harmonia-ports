#!/usr/bin/env python3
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

DEFAULT_C_STD = 'gnu23'
DEFAULT_CPP_STD = 'gnu++20'
ALWAYS_HEADERS = ['libc_headers']

GLOBAL_CFLAGS = ['-O2', '-Wall', '-Wextra', '-Wpointer-arith', '-Wunguarded-availability',
    '-Werror=bool-operation', '-Werror=date-time', '-Werror=format-security',
    '-Werror=int-conversion', '-Werror=multichar', '-Werror=pragma-pack',
    '-Werror=pragma-pack-suspicious-include', '-Werror=sizeof-array-div',
    '-Werror=sizeof-pointer-memaccess', '-Werror=string-plus-int',
    '-Werror=unreachable-code-loop-increment', '-Wno-error=deprecated-declarations',
    '-Wno-c23-extensions', '-Wno-c99-designator', '-Wno-gnu-folding-constant',
    '-Wno-inconsistent-missing-override', '-Wno-error=reorder-init-list',
    '-Wno-reorder-init-list', '-Wno-sign-compare', '-Wno-unused',
    '-DANDROID', '-DNDEBUG', '-UDEBUG', '-D__compiler_offsetof=__builtin_offsetof',
    '-D__ANDROID_UNAVAILABLE_SYMBOLS_ARE_WEAK__', '-faddrsig', '-ffp-contract=off',
    '-fno-exceptions', '-fno-strict-aliasing',
    '-Werror=non-virtual-dtor', '-Werror=address', '-Werror=sequence-point',
    '-Werror=implicit-function-declaration']
GLOBAL_INCLUDES = ['system/core/include', 'system/logging/liblog/include',
    'system/media/audio/include', 'hardware/libhardware/include',
    'hardware/libhardware_legacy/include', 'hardware/ril/include',
    'frameworks/native/include', 'frameworks/native/opengl/include', 'frameworks/av/include']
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


    def exports(self, name, seen=None):
        seen = seen if seen is not None else set()
        name = name.split(':')[-1]
        if name in seen or name not in self.mods or name in self.sysroot_libs:
            return [], []
        seen.add(name)
        m = self.flat(name, 'static')
        norm = list(m.get('export_include_dirs', []))
        sysd = bpf.expand_globs(self.top, [], []) or []
        sysd = [os.path.normpath(os.path.join(self.mods[name][1], d))
                for d in m.get('export_system_include_dirs', [])]
        for g in m.get('export_generated_headers', []):
            gd = self.copy_genrule_include(g.split(':')[-1])
            if gd:
                norm.append(gd)
        for key in ('export_header_lib_headers', 'export_static_lib_headers',
                    'export_shared_lib_headers'):
            for dep in m.get(key, []):
                n, s = self.exports(dep, seen)
                norm += n
                sysd += s
        for dep in m.get('whole_static_libs', []):
            n, s = self.exports(dep, seen)
            norm += n
            sysd += s
        return norm, sysd

    def exported_cflags(self, name, seen=None):
        seen = seen if seen is not None else set()
        name = name.split(':')[-1]
        if name in seen or name not in self.mods or name in self.sysroot_libs:
            return []
        seen.add(name)
        r = self.flat(name, 'static')
        out = [a for f in r.get('export_cflags', []) for a in f.split()]
        for key in ('export_header_lib_headers', 'export_static_lib_headers',
                    'export_shared_lib_headers', 'whole_static_libs'):
            for dep in r.get(key, []):
                out += self.exported_cflags(dep, seen)
        return out

    def dep_cflags(self, m):
        out = []
        for dep in (m.get('header_libs', []) + m.get('static_libs', []) +
                    m.get('whole_static_libs', []) + m.get('shared_libs', [])):
            out += self.exported_cflags(dep)
        return list(dict.fromkeys(out))

    def includes(self, m):
        norm = list(m.get('export_include_dirs', [])) + list(m.get('include_dirs', []))
        sysd = []
        deps = (m.get('header_libs', []) + m.get('static_libs', []) +
                m.get('whole_static_libs', []) + m.get('shared_libs', []) +
                ([] if self.cfg.host else ALWAYS_HEADERS))
        if any(x.endswith('.proto') for x in m.get('srcs', [])):
            kind = (m.get('proto') or {}).get('type', 'lite')
            deps = deps + ['libprotobuf-cpp-full' if kind == 'full' else 'libprotobuf-cpp-lite']
        for dep in deps:
            n, s = self.exports(dep)
            norm += n
            sysd += s
        for g in m.get('generated_headers', []):
            d = self.copy_genrule_include(g)
            if d:
                norm.append(d)
            else:
                self.genrule(g)
        dedup = lambda l: list(dict.fromkeys(os.path.normpath(x) for x in l))
        sysd = dedup(sysd)
        return [x for x in dedup(norm) if x not in sysd], sysd


    def copy_genrule_include(self, name):
        mtype, d, p = self.mods[name]
        if mtype != 'genrule' or 'cp ' not in p.get('cmd', ''):
            return None
        outs = p.get('out', [])
        srcs = [os.path.normpath(os.path.join(d, x)) for x in p.get('srcs', [])
                if not x.startswith(':')]
        if not outs or not all(o.endswith(('.h', '.inc', '.hpp')) for o in outs):
            return None
        o = outs[0]
        tail = o.split('/', 1)[1] if '/' in o else o
        for src in srcs:
            if src.endswith('/' + tail):
                return src[:-len(tail) - 1]
        return None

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
                tname = m.group(1).lstrip(':')
                if tname in p.get('tool_files', []) or tname not in self.mods:
                    args.append('@TOOL@' + os.path.normpath(os.path.join(d, tname)))
                    continue
                tool = self.mods[tname]
                if tool[0] == 'cc_binary':
                    args.append('@EXE@' + self.native_tool(tname))
                    continue
                main = tool[2].get('main') or tool[2]['srcs'][0]
                args += ['python3', '@TOOL@' + os.path.normpath(os.path.join(tool[1], main))]
            elif tok == '$(in)':
                args += ['@INPUT@']
            elif tok == '$(out)':
                args += ['@OUTPUT@']
            else:
                args.append(tok)
        var = 'gen_' + ident(name)
        cmdl = '[' + ', '.join("files(%s)" % q(x[6:]) if x.startswith('@TOOL@') else
                               x[5:] if x.startswith('@EXE@') else q(x) for x in args) + ']'
        self.out.append('%s = custom_target(%s,\n  input: %s,\n  output: %s,\n  command: %s,%s)\n' % (
            var, q(name), qlist(inputs, '  '), q(p['out'][0]), cmdl,
            '\n  capture: true,' if capture else ''))
        self.gens[name] = var
        return var


    def native_tool(self, name):
        var = 'tool_' + ident(name)
        if var in self.emitted:
            return var
        self.emitted.add(var)
        m = self.flat(name, 'static')
        srcs = [s for s in self.sources(m)]
        gens = [x for x in srcs if x.startswith('gen_')]
        files = [x for x in srcs if not x.startswith('gen_')]
        hdrs = [self.genrule(h) for h in m.get('generated_headers', [])]
        incs = list(dict.fromkeys([m['_dir']] + list(m.get('local_include_dirs', [])) +
                                  list(m.get('export_include_dirs', []))))
        self.out.append("%s = executable(%s,\n  %s,%s\n  include_directories: include_directories(%s),\n"
                        "  native: true)\n" % (
            var, q(name + '_native'), qlist(files, '  '),
            ''.join('\n  ' + x + ',' for x in gens + hdrs), qlist(incs, '  ')))
        return var

    def static(self, name):
        var = 'lib_' + ident(name)
        name = name.split(':')[-1]
        var = 'lib_' + ident(name)
        if name in self.sysroot_libs:
            return None
        if self.mods.get(name, ('',))[0] in ('cc_aconfig_library', 'cc_library_headers'):
            return None
        if name.startswith('lib') and self.mods.get(name[3:], ('',))[0] == 'sysprop_library':
            return self.sysprop(name)
        am = re.fullmatch(r'(.+?)(-V\d+)?-cpp', name)
        if am and self.mods.get(am.group(1), ('',))[0] == 'aidl_interface':
            return self.aidl_cpp(name, am.group(1))
        if name not in self.mods or not self.mods[name][0].startswith('cc_') \
                or name in self.externals_wanted:
            self.externals.add(name)
            return None
        if name in self.done:
            return var
        self.done.add(name)
        m = self.flat(name, 'static')
        whole = [v for v in (self.static(x) for x in m.get('whole_static_libs', [])) if v]
        self.static_lib_body(var, name, m, whole)
        return var

    def sysprop(self, name):
        var = 'lib_' + ident(name)
        if name in self.done:
            return var
        self.done.add(name)
        _, d, p = self.mods[name[3:]]
        src = os.path.normpath(os.path.join(d, p['srcs'][0]))
        stem = os.path.basename(src)
        gname = 'sysprop_' + ident(name)
        self.out.append("gen_%s = custom_target(%s,\n  input: %s,\n  output: [%s, %s],\n"
                        "  command: [sysprop_cpp, '--header-dir', '@OUTDIR@', '--public-header-dir',\n"
                        "    '@PRIVATE_DIR@', '--source-dir', '@OUTDIR@', '--include-name', %s, '@INPUT@'])\n" % (
            gname, q(gname), q(src), q(stem + '.cpp'), q(stem + '.h'), q(stem + '.h')))
        self.gens[gname] = 'gen_' + gname
        self.mods[gname] = ('genrule', d, {'out': [stem + '.cpp']})
        self.uses_sysprop = True
        m = {'_dir': d, 'srcs': ['gen:' + gname], 'shared_libs': ['libbase', 'liblog'],
             'include_build_directory': False}
        self.static_lib_body(var, name, m, [])
        return var

    def aidl_cpp(self, name, iface):
        var = 'lib_' + ident(name)
        if name in self.done:
            return var
        self.done.add(name)
        _, d, p = self.mods[iface]
        inc = os.path.normpath(os.path.join(d, p.get('local_include_dir', '')))
        gens = []
        for src in p.get('srcs', []):
            path = os.path.normpath(os.path.join(d, src))
            rel = os.path.relpath(path, inc)
            pkg, base = os.path.split(os.path.splitext(rel)[0])
            short = base[1:] if re.fullmatch(r'I[A-Z].*', base) else base
            hdrs = [base + '.h', 'Bn' + short + '.h', 'Bp' + short + '.h']
            g = 'gen_aidl_' + ident(path)
            self.out.append(
                "%s = custom_target(%s,\n  input: %s,\n  output: [%s],\n"
                "  command: ['sh', '-c', '\"$1\" --lang=cpp --structured -I\"$(realpath \"$2\")\" --header_out \"$4\" "
                "-o \"$4/aidl_src\" \"$(realpath \"$3\")\" && cp \"$4/aidl_src/%s/%s.cpp\" \"$4\"', 'aidl', aidl,\n"
                "    '@CURRENT_SOURCE_DIR@' / %s, '@INPUT@', '@OUTDIR@'])\n" % (
                    g, q(g[4:]), q(path), ', '.join(q(x) for x in [base + '.cpp'] + hdrs),
                    pkg, base, q(inc)))
            gens.append(g)
            self.gens[g[4:]] = g
            self.mods[g[4:]] = ('genrule', d, {'out': [base + '.cpp']})
        self.uses_aidl = True
        m = {'_dir': d, 'srcs': ['gen:' + g[4:] for g in gens],
             'shared_libs': ['libbinder', 'libutils', 'libcutils', 'liblog', 'libbase'],
             'include_build_directory': False}
        self.static_lib_body(var, name, m, [])
        return var

    uses_aidl = False
    uses_bssl_hash = False
    uses_sysprop = False
    emitted = set()
    externals = set()
    externals_wanted = set()
    sysroot_libs = set()

    def on_sysroot(self):
        return 'libc' in self.sysroot_libs

    def stl_link(self, m):
        if self.cfg.host or m.get('stl') in ('none', 'c++_static', 'libc++_static', 'ndk_libc++_static'):
            return []
        return ["'-lc++'", "'-lc++demangle'"]

    def sysroot_link(self, names):
        out = []
        for n in names:
            n = n.split(':')[-1]
            if n in self.sysroot_libs:
                arg = q('-l' + (n[3:] if n.startswith('lib') else n))
                if arg not in out:
                    out.append(arg)
        return out

    def sources(self, m):
        srcs = []
        for s in m.get('srcs', []):
            if s.startswith('gen:') and self.mods.get(s[4:], ('',))[0] == 'cc_object':
                srcs.append(self.obj(s[4:]))
            elif s.startswith('gen:'):
                srcs.append(self.genrule(s[4:]))
            elif s.endswith('.proto'):
                srcs.append(self.proto(s, m))
            else:
                srcs.append(s)
        return srcs

    def proto(self, path, m):
        var = 'gen_' + ident(path)
        if var in self.gens.values():
            return var
        base = os.path.splitext(os.path.relpath(path, m['_dir']))[0]
        kind = (m.get('proto') or {}).get('type', '')
        out = 'lite:@OUTDIR@' if kind == 'lite' else '@OUTDIR@'
        if (m.get('proto') or {}).get('canonical_path_from_root', True):
            nested = os.path.splitext(path)[0]
            base = os.path.basename(nested)
            self.out.append('%s = custom_target(%s,\n  input: %s,\n  output: [%s, %s],\n'
                            "  command: ['sh', '-c', '\"$1\" --cpp_out=%s -I\"$2\" \"$3\" && "
                            "cp \"$4/%s.pb.cc\" \"$4/%s.pb.h\" \"$4\"', 'protoc', protoc, "
                            "'@CURRENT_SOURCE_DIR@', '@INPUT@', '@OUTDIR@'])\n" % (
                var, q(ident(path)), q(path), q(base + '.pb.cc'), q(base + '.pb.h'),
                out.replace('@OUTDIR@', '$4'), nested, nested))
            self.canonical_protos = True
        else:
            self.out.append('%s = custom_target(%s,\n  input: %s,\n  output: [%s, %s],\n'
                            "  command: [protoc, '--cpp_out=%s', '-I@CURRENT_SOURCE_DIR@/' + %s, '@INPUT@'])\n" % (
                var, q(ident(path)), q(path), q(base + '.pb.cc'), q(base + '.pb.h'), out, q(m['_dir'])))
        self.gens[path] = var
        self.mods.setdefault(path, ('proto', m['_dir'], {'out': [base + '.pb.cc']}))
        self.uses_protoc = True
        return var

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
            m[k] = [a for f in m.get(k, []) for a in f.split()]
        m['cflags'] = m['cflags'] + [f for f in self.dep_cflags(m) if f not in m['cflags']]
        ext = m.get('_dir', '').startswith(('external/', 'vendor/', 'hardware/'))
        pre = GLOBAL_CFLAGS + (EXTERNAL_CFLAGS if ext else [])
        post = NO_OVERRIDE_CFLAGS + (NO_OVERRIDE_EXTERNAL_CFLAGS if ext else [])
        c = ['-std=' + cstd] + pre + m.get('cflags', []) + m.get('conlyflags', []) + post
        cpp = (['-std=' + cppstd] + pre + GLOBAL_CPPFLAGS + m.get('cflags', []) +
               m.get('cppflags', []) + post)
        cpp.insert(1, '-frtti' if m.get('rtti') else '-fno-rtti')
        if m.get('stl') == 'none':
            cpp.append('-nostdinc++')
        elif not self.cfg.host:
            cpp.append('-nostdinc++')
        asm = GLOBAL_ASFLAGS + m.get('asflags', [])
        return c, cpp, asm

    uses_protoc = False
    canonical_protos = False
    global_includes = GLOBAL_INCLUDES
    explicit_global_includes = False

    def static_lib_body(self, var, name, m, whole):
        srcs = self.sources(m)
        norm, sysd = self.includes(m)
        if m.get('include_build_directory', True) and m.get('_dir'):
            norm = norm + [m['_dir']] if m['_dir'] not in norm else norm
        if self.explicit_global_includes or (not self.cfg.host and not self.on_sysroot()):
            norm = norm + [d for d in self.global_includes
                           if d not in norm and os.path.isdir(os.path.join(self.top, d))]
        c, cpp, asm = self.args(m, None)
        incs = 'include_directories(%s)' % qlist(norm, '  ')
        sysargs = ' + [%s]' % ', '.join("'-isystem', meson.current_source_dir() / %s" % q(x)
                                         for x in sysd) if sysd else ''
        libcxx_dep = any(d.startswith('libc++') for d in
                         m.get('static_libs', []) + m.get('whole_static_libs', []))
        uses_libcxx = m.get('stl') != 'none' or libcxx_dep
        stl = '' if self.cfg.host or not uses_libcxx else 'libcxx_isystem + '
        gens = [s for s in srcs if s.startswith(('gen_', 'obj_'))]
        files = [s for s in srcs if not s.startswith(('gen_', 'obj_'))]
        csrc = [s for s in files if not s.endswith('.S')]
        ssrc = [s for s in files if s.endswith('.S')]
        gen_s = [g for g in gens if g.startswith('gen_') and self.gen_out(g).endswith('.S')]
        gen_c = [g for g in gens if g not in gen_s]
        hdrs = [self.gens[h] for h in m.get('generated_headers', []) if h in self.gens]
        parts = []
        if ssrc or gen_s:
            self.out.append('%s_asm = static_library(%s,\n  %s,%s\n  c_args: %s%s,\n'
                            '  include_directories: %s,\n  pic: true)\n' % (
                var, q(name + '_asm'), qlist(ssrc, '  '),
                ('\n  ' + ', '.join(gen_s) + ',') if gen_s else '', qlist(asm, '  '), sysargs, incs))
            parts.append(var + '_asm')
        self.out.append('%s = static_library(%s,\n  %s,%s%s\n  c_args: %s%s,\n  cpp_args: %s%s%s,\n'
                        '  include_directories: %s,\n  link_whole: [%s],\n  pic: true)\n' % (
            var, q(name), qlist(csrc, '  '),
            ('\n  ' + ', '.join(gen_c) + ',') if gen_c else '',
            ('\n  ' + ', '.join(hdrs) + ',') if hdrs else '',
            qlist(c, '  '), sysargs, stl, qlist(cpp, '  '), sysargs, incs, ', '.join(parts + whole)))
        self.emitted.add(var)

    def gen_out(self, var):
        name = [k for k, v in self.gens.items() if v == var][0]
        return self.mods[name][2]['out'][0]

    def is_ext(self, name):
        return (name not in self.mods or not self.mods[name][0].startswith('cc_')
                or name in self.externals_wanted)

    def ext_closure(self, name, link, whole, seen):
        out = []
        m = self.flat(name, link)
        for key, w in (('whole_static_libs', True), ('static_libs', False)):
            for d in m.get(key, []):
                d = d.split(':')[-1]
                if d in seen:
                    continue
                seen.add(d)
                if d in self.sysroot_libs:
                    out.append((q('-l' + (d[3:] if d.startswith('lib') else d)), False))
                elif self.is_ext(d):
                    out.append(('ext_' + ident(d), w and whole and d not in self.externals_wanted))
                else:
                    out += self.ext_closure(d, 'static', w and whole, seen)
        return out

    def shared(self, name):
        self.done_shared.add(name)
        m = self.flat(name, 'shared')
        var = 'so_' + ident(name)
        whole = [v for v in (self.static(x) for x in m.get('whole_static_libs', [])) if v]
        static = [v for v in (self.static(x) for x in m.get('static_libs', [])) if v]
        self.static_lib_body(var + '_objs', name + '_objs', m, whole)
        link = ([] if self.on_sysroot() else ["'-nostdlib'"]) + ["'-Wl,--gc-sections'", "'-Wl,--no-demangle'"] + \
            [q(a) for x in m.get('ldflags', []) for a in x.split()]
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
        shared = ['so_' + ident(x) for x in m.get('shared_libs', []) + sysl
                  if x != name and x not in self.sysroot_libs]
        link_sys = self.sysroot_link(m.get('shared_libs', []) + sysl)
        objs = []
        if not m.get('nocrt') and not self.on_sysroot():
            objs = ['obj_crtbegin_so', 'obj_crtend_so']
        for ext, whole in self.ext_closure(name, 'shared', True, set()):
            if whole:
                link += ["'-Wl,--whole-archive'", ext, "'-Wl,--no-whole-archive'"]
            else:
                link.append(ext)
        link += link_sys + self.stl_link(m)
        if not self.on_sysroot():
            link.append('ext_libclang_rt_builtins')
            self.externals.add('libclang_rt.builtins')
        stem = m.get('stem', name) + m.get('suffix', '')
        pfx, base = ('lib', stem[3:]) if stem.startswith('lib') else ('', stem)
        inject = m.get('inject_bssl_hash')
        suffix = ''
        if inject:
            link.append(q('-Wl,-soname,' + pfx + base + '.so'))
            suffix = "\n  name_suffix: 'so.unhashed',"
        self.out.append(
            '%s = shared_library(%s,\n  objects: [%s%s_objs.extract_all_objects(recursive: true)],\n'
            '  link_with: [%s],\n  link_args: [%s],\n  link_depends: [%s],\n'
            '  name_prefix: %s,%s\n  install: %s)\n' % (
                var, q(base), ''.join(o + ', ' for o in objs), var, ', '.join(static + shared),
                ', '.join(link), ', '.join(deps), q(pfx), suffix, 'false' if inject else 'true'))
        if inject:
            self.out.append("%s_hashed = custom_target(%s,\n  input: %s,\n  output: %s,\n"
                            "  command: [bssl_inject_hash, '@INPUT@', '@OUTPUT@'],\n"
                            "  install: true, install_dir: get_option('libdir'))\n" % (
                var, q(pfx + base + '.so.hashed'), var, q(pfx + base + '.so')))
        return var

    SYSTEM_LIBS = ('libc', 'libm', 'libdl', 'libdl_android', 'libc++', 'libc++_static', 'libc++demangle')

    def static_closure(self, name):
        seen, order = set(), []

        def walk(n, top):
            n = n.split(':')[-1]
            if n in seen or n in self.SYSTEM_LIBS:
                return
            seen.add(n)
            if not top:
                order.append(n)
            if n in self.sysroot_libs or n not in self.mods or not self.mods[n][0].startswith('cc_'):
                return
            r = self.flat(n, 'static')
            protos = [x for x in r.get('srcs', []) if x.endswith('.proto')]
            if protos:
                kind = (r.get('proto') or {}).get('type', 'lite')
                walk('libprotobuf-cpp-full' if kind == 'full' else 'libprotobuf-cpp-lite', False)
            for d in (r.get('whole_static_libs', []) + r.get('static_libs', []) +
                      r.get('shared_libs', [])):
                walk(d, False)
        walk(name, True)
        return order

    def static_link_args(self, name, m):
        if self.cfg.host:
            return ["'-Wl,--gc-sections'"]
        if name in self.mixed:
            return ["'-Wl,--gc-sections'"] + self.stl_link(m)
        return ["'-static'", "'-Wl,--gc-sections'"]

    def binary(self, name):
        m = self.flat(name, 'static')
        var = 'bin_' + ident(name)
        if name in self.force_static:
            deps = self.static_closure(name)
            static = [v for v in (self.static(x) for x in deps) if v]
            link = [q('-l' + (d[3:] if d.startswith('lib') else d)) for d in deps if d in self.sysroot_libs]
            link += ['ext_' + ident(d) for d in deps
                     if d not in self.sysroot_libs and d not in self.done and self.is_ext(d) and
                     self.mods.get(d, ('',))[0] not in ('cc_aconfig_library', 'cc_library_headers')]
            for d in deps:
                if d not in self.sysroot_libs and d not in self.done and self.is_ext(d):
                    self.externals.add(d)
            self.static_lib_body(var + '_objs', name + '_objs', m, [])
            ldflags = [a for x in m.get('ldflags', []) for a in x.split()]
            inject = m.get('inject_bssl_hash') or any(
                self.flat(d, 'static').get('inject_bssl_hash') for d in deps
                if d in self.mods and self.mods[d][0].startswith('cc_') and d not in self.sysroot_libs)
            out = name + '.unhashed' if inject else name
            self.out.append('%s = executable(%s,\n  objects: %s_objs.extract_all_objects(recursive: true),\n'
                            '  link_with: [%s],\n  link_args: [%s],\n  install: %s)\n' % (
                var, q(out), var, ', '.join(static),
                ', '.join(self.static_link_args(name, m) + [q(a) for a in ldflags] + link +
                          ([] if self.cfg.host or name in self.mixed else ["'-lc++demangle'"])),
                'false' if inject else 'true'))
            if inject:
                self.uses_bssl_hash = True
                self.out.append("%s_hashed = custom_target(%s,\n  input: %s,\n  output: %s,\n"
                                "  command: [bssl_inject_hash, '@INPUT@', '@OUTPUT@'],\n"
                                "  build_by_default: true,\n"
                                "  install: true, install_dir: get_option('bindir'))\n" % (
                    var, q(name), var, q(name)))
            return var
        static = [v for v in (self.static(x) for x in
                              m.get('whole_static_libs', []) + m.get('static_libs', [])) if v]
        self.static_lib_body(var + '_objs', name + '_objs', m, [])
        ldflags = [a for x in m.get('ldflags', []) for a in x.split()]
        link, deps = [], []
        vs = m.get('version_script')
        if vs:
            link.append("'-Wl,--version-script=' + meson.current_source_dir() / %s" % q(vs))
            deps.append('files(%s)' % q(vs))
        for ext, whole in self.ext_closure(name, 'static', False, set()):
            link.append(ext)
        out = name + m.get('suffix', '')
        if self.cfg.host:
            self.out.append('%s = executable(%s,\n  objects: %s_objs.extract_all_objects(recursive: true),\n  link_with: [%s],\n'
                            '  link_args: [%s],\n  install: true)\n' % (
                var, q(out), var, ', '.join(static), ', '.join(link)))
            return var
        if '-shared' not in ldflags:
            return self.executable(name, m, var, static, ldflags, link)
        link = ["'-nostdlib'", "'-Bstatic'", "'-Wl,--gc-sections'", "'-Wl,--no-demangle'"] + \
            [q(a) for a in ldflags if a != '-shared'] + link
        link.append('ext_libclang_rt_builtins')
        self.externals.add('libclang_rt.builtins')
        prefix = m.get('prefix_symbols')
        self.out.append('%s_unprefixed = shared_library(%s,\n  objects: %s_objs.extract_all_objects(recursive: true),\n'
                        '  link_with: [%s],\n  link_args: [%s],\n  link_depends: [%s],\n'
                        "  name_prefix: '', name_suffix: 'unprefixed',\n  install: false)\n" % (
            var, q(out), var, ', '.join(static), ', '.join(link), ', '.join(deps)))
        if prefix:
            self.out.append('%s = custom_target(%s,\n  input: %s_unprefixed,\n  output: %s,\n'
                            "  command: [objcopy, '--prefix-symbols=%s', '@INPUT@', '@OUTPUT@'],\n"
                            "  install: true, install_dir: get_option('bindir'))\n" % (
                var, q(out), var, q(out), prefix))
        return var

    def executable(self, name, m, var, static, ldflags, link):
        sysl = m.get('system_shared_libs')
        if sysl is None:
            sysl = ['libc', 'libm', 'libdl']
        dyn = m.get('shared_libs', []) + sysl
        shared = ['so_' + ident(x) for x in dyn if x not in self.sysroot_libs and x in self.done_shared]
        args = [q(a) for a in ldflags] + link + self.sysroot_link(dyn) + self.stl_link(m)
        if m.get('static_executable'):
            args = ["'-static'"] + args
        out = m.get('stem', name) + m.get('suffix', '')
        self.out.append('%s = executable(%s,\n  objects: %s_objs.extract_all_objects(recursive: true),\n'
                        '  link_with: [%s],\n  link_args: [%s],\n  install: true)\n' % (
            var, q(out), var, ', '.join(static + shared), ', '.join(args)))
        return var

    done_shared = set()
    force_static = set()
    mixed = set()

    def obj(self, name):
        var = 'obj_' + ident(name)
        if var in self.emitted:
            return var
        self.emitted.add(var)
        m = self.flat(name, 'static')
        objs = [self.obj(o) for o in m.get('objs', [])]
        self.static_lib_body(var + '_lib', name, m, [])
        script = m.get('linker_script')
        tflag = ("'-T', meson.current_source_dir() / %s, " % q(os.path.join(m['_dir'], script))) if script else ''
        self.out.append('%s = custom_target(%s,\n  input: [%s_lib%s],\n  output: %s,\n'
                        "  command: [ld_r, '-r', %s'-o', '@OUTPUT@', '--whole-archive', '@INPUT@'],\n  build_by_default: true)\n" % (
            var, q(name + '.o'), var, ''.join(', ' + o for o in objs), q(name + '.o'), tflag))
        return var


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--top', required=True)
    ap.add_argument('--arch', default='x86_64')
    ap.add_argument('--flag', action='append', default=[])
    ap.add_argument('--bp', action='append', required=True)
    ap.add_argument('--shared', action='append', default=[])
    ap.add_argument('--binary', action='append', default=[])
    ap.add_argument('--static-binary', action='append', default=[])
    ap.add_argument('--mixed-binary', action='append', default=[])
    ap.add_argument('--host', action='store_true')
    ap.add_argument('--global-includes',
                    help='comma-separated subset of Soong\'s global include dirs the port ships')
    ap.add_argument('--static', action='append', default=[])
    ap.add_argument('--object', action='append', default=[])
    ap.add_argument('--sysroot-lib', action='append', default=[],
                    help='module installed in the sysroot by another port (-lNAME)')
    ap.add_argument('--external', action='append', default=[],
                    help='treat this module as provided by the port (ext_NAME)')
    a = ap.parse_args()
    flags = {}
    for f in a.flag:
        k, v = f.split('=', 1)
        flags[k] = {'true': True, 'false': False}.get(v, v)
    g = Gen(a.top, a.bp, bpf.Config(a.arch, 'static', flags, host=a.host))
    if a.global_includes is not None:
        g.global_includes = [x for x in a.global_includes.split(',') if x]
        g.explicit_global_includes = True
    g.sysroot_libs.update(a.sysroot_lib)
    for o in a.object:
        g.obj(o)
    for s in a.static:
        g.static(s)
    g.externals_wanted.update(a.external)
    for s in a.shared:
        g.shared(s)
    g.force_static.update(a.static_binary + a.mixed_binary)
    g.mixed.update(a.mixed_binary)
    for b in a.binary + a.static_binary + a.mixed_binary:
        g.binary(b)
    print('# Generated by scripts/bp-to-meson.py from Android.bp (%s); do not edit.' % a.arch)
    print('# Provided by the hand-written meson.build: %s\n' % ', '.join(
        'ext_' + ident(x) for x in sorted(g.externals)))
    print('\n'.join(g.out))


if __name__ == '__main__':
    main()
