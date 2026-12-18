#!/usr/bin/env python3
import argparse
import json
import os
import re
import sys


TOKEN = re.compile(r'''
    (?P<ws>\s+|//[^\n]*|/\*.*?\*/)
  | (?P<str>"(?:\\.|[^"\\])*"|`[^`]*`)
  | (?P<num>-?\d+)
  | (?P<ident>[A-Za-z_][A-Za-z0-9_.]*)
  | (?P<op>\+=|[{}\[\](),:=+@])
''', re.S | re.X)


def tokenize(text):
    pos, out = 0, []
    while pos < len(text):
        m = TOKEN.match(text, pos)
        if not m:
            raise SyntaxError("bad token at %r" % text[pos:pos + 40])
        pos = m.end()
        kind = m.lastgroup
        if kind == 'ws':
            continue
        out.append((kind, m.group(kind)))
    return out


MISSING_DEFAULTS = set()
QUIET = False


class Bound:
    def __init__(self, name):
        self.name = name


class Select:
    def __init__(self, conds, cases):
        self.conds, self.cases = conds, cases


class Parser:
    def __init__(self, toks, variables):
        self.t, self.i, self.vars = toks, 0, variables

    def peek(self, k=0):
        return self.t[self.i + k] if self.i + k < len(self.t) else (None, None)

    def take(self, val=None):
        tok = self.t[self.i]
        if val is not None and tok[1] != val:
            raise SyntaxError("expected %s got %s" % (val, tok))
        self.i += 1
        return tok

    def file(self):
        modules = []
        while self.i < len(self.t):
            kind, val = self.take()
            nxt = self.peek()[1]
            if nxt in ('=', '+='):
                self.take()
                v = self.expr()
                if nxt == '+=':
                    v = add(self.vars[val], v)
                self.vars[val] = v
            elif nxt == '{':
                modules.append((val, self.map()))
            else:
                raise SyntaxError("unexpected %s %s" % (val, nxt))
        return modules

    def expr(self):
        v = self.atom()
        while self.peek()[1] == '+':
            self.take()
            v = add(v, self.atom())
        return v

    def atom(self):
        kind, val = self.peek()
        if kind == 'str':
            self.take()
            return json.loads(val) if val[0] == '"' else val[1:-1]
        if kind == 'num':
            self.take()
            return int(val)
        if val == '[':
            self.take()
            out = []
            while self.peek()[1] != ']':
                out.append(self.expr())
                if self.peek()[1] == ',':
                    self.take()
            self.take(']')
            return out
        if val == '{':
            return self.map()
        if kind == 'ident':
            self.take()
            if val in ('true', 'false'):
                return val == 'true'
            if val == 'unset':
                return None
            if val == 'select' and self.peek()[1] == '(':
                return self.select()
            if self.peek()[1] == '(':
                return self.call(val)
            return self.vars[val]
        raise SyntaxError("bad atom %s" % (val,))

    def call(self, name):
        self.take('(')
        args = []
        while self.peek()[1] != ')':
            args.append(self.expr())
            if self.peek()[1] == ',':
                self.take()
        self.take(')')
        return (name, tuple(args))

    def select(self):
        self.take('(')
        if self.peek()[1] == '(':
            self.take('(')
            conds = []
            while self.peek()[1] != ')':
                conds.append(self.call(self.take()[1]))
                if self.peek()[1] == ',':
                    self.take()
            self.take(')')
        else:
            conds = [self.call(self.take()[1])]
        self.take(',')
        self.take('{')
        cases = []
        while self.peek()[1] != '}':
            if self.peek()[1] == '(':
                self.take('(')
                pat = []
                while self.peek()[1] != ')':
                    pat.append(self.atom_pattern())
                    if self.peek()[1] == ',':
                        self.take()
                self.take(')')
            else:
                pat = [self.atom_pattern()]
            self.take(':')
            saved = dict(self.vars)
            for p in pat:
                if isinstance(p, tuple) and p[0] == '@':
                    self.vars[p[1]] = Bound(p[1])
            cases.append((pat, self.expr()))
            self.vars = saved
            if self.peek()[1] == ',':
                self.take()
        self.take('}')
        if self.peek()[1] == ',':
            self.take()
        self.take(')')
        return Select(conds, cases)

    def atom_pattern(self):
        kind, val = self.take()
        if val == 'any' and self.peek()[1] == '@':
            self.take('@')
            return ('@', self.take()[1])
        if kind == 'str':
            return json.loads(val)
        if val in ('true', 'false'):
            return val == 'true'
        return val

    def map(self):
        self.take('{')
        out = {}
        while self.peek()[1] != '}':
            key = self.take()[1]
            self.take(':')
            out[key] = self.expr()
            if self.peek()[1] == ',':
                self.take()
        self.take('}')
        return out


def add(a, b):
    lazy = lambda v: isinstance(v, (Select, Bound)) or (isinstance(v, tuple) and v and v[0] == '+')
    if lazy(a) or lazy(b):
        return ('+', a, b)
    if isinstance(a, list):
        return a + b
    if isinstance(a, str):
        return a + b
    if isinstance(a, dict):
        out = dict(a)
        for k, v in b.items():
            out[k] = add(out[k], v) if k in out else v
        return out
    return a + b


class Config:
    def __init__(self, arch, link, flags, host=False):
        self.arch, self.link, self.flags, self.host = arch, link, flags, host

    def targets(self):
        if self.host:
            return ('host', 'linux', 'glibc', 'linux_glibc', 'not_windows', 'host_linux',
                    'linux_' + self.arch, 'linux_glibc_' + self.arch)
        return ('android', 'bionic', 'linux', 'not_windows', 'android_' + self.arch,
                'linux_' + self.arch)

    def cond(self, call):
        name, args = call
        if name == 'arch':
            return self.arch
        if name == 'os':
            return 'linux_glibc' if self.host else 'android'
        if name == 'release_flag':
            return self.flags.get(args[0], None)
        if name == 'soong_config_variable':
            return self.flags.get('%s:%s' % args, None)
        if name == 'product_variable':
            return self.flags.get(args[0], None)
        if name == 'variant':
            return None
        raise ValueError("unknown select condition %s" % name)


def bind(v, binds):
    if isinstance(v, Bound):
        return binds[v.name]
    if isinstance(v, list):
        return [bind(x, binds) for x in v]
    if isinstance(v, dict):
        return {k: bind(x, binds) for k, x in v.items()}
    if isinstance(v, tuple) and v and v[0] == '+':
        return ('+', bind(v[1], binds), bind(v[2], binds))
    return v


def resolve(v, cfg):
    if isinstance(v, Select):
        got = [cfg.cond(c) for c in v.conds]
        for pat, val in v.cases:
            binds = {}
            ok = True
            for p, g in zip(pat, got):
                if isinstance(p, tuple) and p[0] == '@':
                    if g is None:
                        ok = False
                    binds[p[1]] = g
                elif not (p == 'default' or (p == 'any' and g is not None) or p == g):
                    ok = False
            if ok:
                return resolve(bind(val, binds), cfg)
        return None
    if isinstance(v, tuple) and v and v[0] == '+':
        a, b = resolve(v[1], cfg), resolve(v[2], cfg)
        if a is None:
            return b
        if b is None:
            return a
        return add(a, b)
    if isinstance(v, list):
        return [resolve(x, cfg) for x in v]
    if isinstance(v, dict):
        return {k: resolve(x, cfg) for k, x in v.items()}
    return v


ARCH_SUFFIX = {'x86_64': ['x86_64'], 'arm64': ['arm64']}
TARGETS = ['android', 'bionic', 'linux', 'linux_glibc_no', 'not_windows',
           'android64', 'linux_bionic_no']
MERGE_LISTS = {'srcs', 'exclude_srcs', 'cflags', 'cppflags', 'conlyflags',
               'asflags', 'ldflags', 'include_dirs', 'local_include_dirs',
               'export_include_dirs', 'whole_static_libs', 'static_libs',
               'shared_libs', 'header_libs', 'generated_sources',
               'generated_headers', 'system_shared_libs', 'exclude_static_libs',
               'exclude_shared_libs', 'exclude_header_libs', 'defaults'}


def merge(dst, src):
    for k, v in src.items():
        if isinstance(v, list) and isinstance(dst.get(k), list):
            dst[k] = dst.get(k, []) + v
        elif isinstance(v, dict) and isinstance(dst.get(k), dict):
            merge(dst[k], v)
        else:
            dst[k] = v


def apply_variants(props, cfg, link):
    out = {k: v for k, v in props.items()
           if k not in ('arch', 'target', 'multilib', 'shared', 'static',
                        'product_variables', 'soong_config_variables',
                        'sanitize', 'lto', 'afdo', 'tidy_checks')}
    for a in ARCH_SUFFIX[cfg.arch]:
        if a in props.get('arch', {}):
            merge(out, apply_variants(props['arch'][a], cfg, link))
    tgt = props.get('target', {})
    for t in cfg.targets():
        if t in tgt:
            merge(out, apply_variants(tgt[t], cfg, link))
    if 'lib64' in props.get('multilib', {}):
        merge(out, apply_variants(props['multilib']['lib64'], cfg, link))
    if link in props:
        merge(out, apply_variants(props[link], cfg, link))
    for var, val in props.get('product_variables', {}).items():
        v = cfg.flags.get(var)
        if v:
            if not isinstance(v, bool):
                val = {k: [x.replace('%d', str(v)).replace('%s', str(v)) for x in l]
                       if isinstance(l, list) else l for k, l in val.items()}
            merge(out, apply_variants(val, cfg, link))
    return out


def expand_globs(top, srcs, excludes):
    import glob as g
    def walk(pats):
        out = []
        for x in pats:
            if '*' in x and not x.startswith('gen:'):
                hits = sorted(os.path.relpath(h, top) for h in
                              g.glob(os.path.join(top, x), recursive=True))
                out += [h for h in hits if os.path.isfile(os.path.join(top, h))]
            else:
                out.append(x)
        return out
    ex = set(walk(excludes))
    seen, res = set(), []
    for x in walk(srcs):
        if x not in ex and x not in seen:
            seen.add(x)
            res.append(x)
    return res


def flatten(top, bpfiles, name, cfg, link):
    mods, aliases = {}, {}
    for bp in bpfiles:
        variables = {}
        text = open(os.path.join(top, bp)).read()
        for mtype, props in Parser(tokenize(text), variables).file():
            props = resolve(props, cfg)
            if mtype == 'soong_config_module_type':
                aliases[props['name']] = props['module_type']
                continue
            mtype = aliases.get(mtype, mtype)
            if 'name' not in props:
                continue
            prev = mods.get(props['name'])
            if prev and prev[0].startswith('cc_') and not mtype.startswith('cc_'):
                continue
            mods[props['name']] = (mtype, os.path.dirname(bp), props)

    def build(n, seen=()):
        mtype, d, props = mods[n]
        out = {}
        for dflt in props.get('defaults', []):
            if dflt in seen:
                continue
            if dflt not in mods:
                MISSING_DEFAULTS.add(dflt)
                if not QUIET:
                    print("warning: %s: unknown defaults %s" % (n, dflt), file=sys.stderr)
                continue
            merge(out, build(dflt, seen + (n,)))
        own = apply_variants(props, cfg, link)
        own.pop('defaults', None)
        for key in ('srcs', 'exclude_srcs', 'local_include_dirs',
                    'export_include_dirs', 'version_script'):
            if key in own:
                own[key] = expand(own[key], d)
        own['include_dirs'] = own.get('include_dirs', []) + own.pop('local_include_dirs', [])
        merge(out, own)
        return out

    def expand(v, d):
        single = isinstance(v, str)
        out = []
        for x in ([v] if single else v):
            if x.startswith(':') or x.startswith('//'):
                ref = x.split(':')[-1].split('{')[0]
                if ref in mods and mods[ref][0] == 'filegroup':
                    fd, fp = mods[ref][1], mods[ref][2]
                    base = os.path.join(fd, fp.get('path', ''))
                    out += expand([os.path.join(fp.get('path', ''), s) if not s.startswith(':') else s
                                   for s in fp.get('srcs', [])], fd)
                else:
                    out.append('gen:' + ref)
            else:
                out.append(os.path.normpath(os.path.join(d, x)))
        return out[0] if single and len(out) == 1 else out

    mtype, d, _ = mods[name]
    res = build(name)
    res['_type'], res['_dir'] = mtype, d
    res['srcs'] = expand_globs(top, res.get('srcs', []), res.get('exclude_srcs', []))
    return res, mods


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--top', required=True)
    ap.add_argument('--arch', default='x86_64')
    ap.add_argument('--link', default='shared', choices=['shared', 'static'])
    ap.add_argument('--flag', action='append', default=[])
    ap.add_argument('--bp', action='append', required=True)
    ap.add_argument('--closure', action='store_true')
    ap.add_argument('module', nargs='+')
    a = ap.parse_args()
    flags = {}
    for f in a.flag:
        k, v = f.split('=', 1)
        flags[k] = {'true': True, 'false': False}.get(v, v)
    cfg = Config(a.arch, a.link, flags)
    if a.closure:
        closure(a.top, a.bp, a.module, cfg)
        return
    res, _ = flatten(a.top, a.bp, a.module[0], cfg, a.link)
    json.dump(res, sys.stdout, indent=1, sort_keys=True)


def closure(top, bpfiles, roots, cfg):
    _, mods = flatten(top, bpfiles, roots[0], cfg, cfg.link)
    seen, order, missing = set(), [], set()

    def walk(n, link):
        if n in seen:
            return
        seen.add(n)
        if n not in mods:
            missing.add(n)
            return
        res, _ = flatten(top, bpfiles, n, cfg, link)
        for d in res.get('whole_static_libs', []) + res.get('static_libs', []):
            walk(d, 'static')
        order.append((n, res))
    for r in roots:
        walk(r, cfg.link)
    for n, res in order:
        print('%-40s %-22s %-28s srcs=%d gen=%s' % (
            n, res['_type'], res['_dir'], len(res.get('srcs', [])),
            res.get('generated_sources', []) + res.get('generated_headers', [])))
    print('missing:', ' '.join(sorted(missing)))


if __name__ == '__main__':
    main()
