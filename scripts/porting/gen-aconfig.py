import argparse
import glob
import os
import re

FIELD = re.compile(r'(\w+):\s*("(?:[^"\\]|\\.)*"|\w+)')


def blocks(text, kind):
    out = []
    for m in re.finditer(r'\b%s\s*\{' % kind, text):
        depth, i = 1, m.end()
        while depth:
            depth += {'{': 1, '}': -1}.get(text[i], 0)
            i += 1
        out.append(dict((k, v.strip('"')) for k, v in FIELD.findall(text[m.end():i - 1])))
    return out


def value_set_dirs(top):
    dirs = {}
    for bp in glob.glob(os.path.join(top, 'build/release/**/Android.bp'), recursive=True):
        text = open(bp).read()
        for m in re.finditer(r'aconfig_value_set\s*\{[^}]*name:\s*"([^"]+)"', text):
            dirs[m.group(1)] = os.path.dirname(bp)
    return dirs


def release_values(top, release, sets, seen=None):
    seen = seen if seen is not None else set()
    if release in seen:
        return {}
    seen.add(release)
    path = glob.glob(os.path.join(top, 'build/release/**/release_configs', release + '.textproto'),
                     recursive=True)
    if not path:
        raise SystemExit('unknown release ' + release)
    text = open(path[0]).read()
    values = {}
    for parent in re.findall(r'inherits:\s*"([^"]+)"', text):
        values.update(release_values(top, parent, sets, seen))
    for vs in re.findall(r'aconfig_value_sets:\s*"([^"]+)"', text):
        for f in sorted(glob.glob(os.path.join(sets.get(vs, '/nonexistent'), '*', '*.textproto'))):
            for fv in blocks(open(f).read(), 'flag_value'):
                values[(fv['package'], fv['name'])] = fv['state'] == 'ENABLED'
    return values


def header(package, flags, values):
    macro = package.replace('.', '_').upper()
    ns = package.replace('.', '::')
    c = package.replace('.', '_')
    lines = ['#pragma once', '']
    for f in flags:
        v = 'true' if values.get((package, f['name']), f.get('state') == 'ENABLED') else 'false'
        lines += ['#ifndef %s_%s' % (macro, f['name'].upper()),
                  '#define %s_%s %s' % (macro, f['name'].upper(), v), '#endif']
    lines += ['', '#ifdef __cplusplus', 'namespace %s {' % ns]
    for f in flags:
        lines.append('constexpr inline bool %s() { return %s_%s; }' % (f['name'], macro, f['name'].upper()))
    lines += ['}', 'extern "C" {', '#endif']
    for f in flags:
        lines.append('static inline bool %s_%s(void) { return %s_%s; }' % (c, f['name'], macro, f['name'].upper()))
    lines += ['#ifdef __cplusplus', '}', '#endif', '']
    return '\n'.join(lines)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--top', required=True)
    ap.add_argument('--release', required=True)
    ap.add_argument('--out', required=True)
    ap.add_argument('declarations', nargs='+')
    a = ap.parse_args()
    values = release_values(a.top, a.release, value_set_dirs(a.top))
    os.makedirs(a.out, exist_ok=True)
    for decl in a.declarations:
        text = open(os.path.join(a.top, decl)).read()
        package = re.search(r'package:\s*"([^"]+)"', text).group(1)
        flags = blocks(text, 'flag')
        path = os.path.join(a.out, package.replace('.', '_') + '.h')
        with open(path, 'w') as f:
            f.write(header(package, flags, values))
        print('wrote', path)


if __name__ == '__main__':
    main()
