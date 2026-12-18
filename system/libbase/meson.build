project('libbase', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++23', 'warning_level=0'])

fmtlib_dir = get_option('fmtlib_dir')
fmt_inc = include_directories(fmtlib_dir / 'include')

# fmtlib is linked in whole, as upstream does (whole_static_libs).
fmtlib = static_library('fmt',
  fmtlib_dir / 'src/format.cc',
  include_directories: fmt_inc,
  cpp_args: ['-fno-exceptions', '-UNDEBUG'],
  pic: true)

liblog = dependency('liblog')

# Shared for consumers; static (with fmtlib) because libbinder and others link
# libbase statically upstream and re-export its symbols.
libbase = both_libraries('base',
  'chrono_utils.cpp',
  'cmsg.cpp',
  'file.cpp',
  'hex.cpp',
  'logging.cpp',
  'mapped_file.cpp',
  'parsebool.cpp',
  'parsenetaddress.cpp',
  'posix_strerror_r.cpp',
  'process.cpp',
  'properties.cpp',
  'result.cpp',
  'stringprintf.cpp',
  'strings.cpp',
  'threads.cpp',
  'test_utils.cpp',
  'errors_unix.cpp',
  include_directories: [include_directories('include'), fmt_inc],
  cpp_args: ['-D_FILE_OFFSET_BITS=64'],
  dependencies: liblog,
  link_whole: fmtlib,
  pic: true,
  install: true)

install_subdir('include/android-base', install_dir: get_option('includedir'))
install_subdir(fmtlib_dir / 'include/fmt', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libbase.get_shared_lib(), name: 'libbase', description: 'Android base library',
  requires: 'liblog')
