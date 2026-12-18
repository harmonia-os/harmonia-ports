project('libbase-host', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++23', 'warning_level=0'])

liblog_dir = get_option('liblog_dir')
fmtlib_dir = get_option('fmtlib_dir')

fmt_inc = include_directories(fmtlib_dir / 'include')
log_inc = include_directories(liblog_dir / 'include')
base_inc = include_directories('include')
cutils_inc = include_directories(get_option('cutils_include'))

fmtlib = static_library('fmt', fmtlib_dir / 'src/format.cc',
  include_directories: fmt_inc, cpp_args: ['-fno-exceptions'])

liblog = static_library('log',
  files(liblog_dir / 'log_event_list.cpp', liblog_dir / 'log_event_write.cpp',
        liblog_dir / 'logger_name.cpp', liblog_dir / 'logger_read.cpp',
        liblog_dir / 'logger_write.cpp', liblog_dir / 'logprint.cpp',
        liblog_dir / 'properties.cpp'),
  include_directories: [log_inc, base_inc, cutils_inc],
  cpp_args: ['-DLIBLOG_LOG_TAG=1006', '-DSNET_EVENT_LOG_TAG=1397638484',
             '-DANDROID_DEBUGGABLE=0'],
  install: true)

libbase_srcs = []
foreach f : ['chrono_utils', 'cmsg', 'file', 'hex', 'logging', 'mapped_file',
             'parsebool', 'parsenetaddress', 'posix_strerror_r', 'process',
             'properties', 'result', 'stringprintf', 'strings', 'threads',
             'test_utils', 'errors_unix']
  libbase_srcs += f + '.cpp'
endforeach
libbase = static_library('base', libbase_srcs,
  include_directories: [base_inc, log_inc, fmt_inc],
  cpp_args: ['-D_FILE_OFFSET_BITS=64'],
  link_whole: fmtlib,
  install: true)

install_subdir('include/android-base', install_dir: get_option('includedir'))
install_subdir(fmtlib_dir / 'include/fmt', install_dir: get_option('includedir'))
install_subdir(liblog_dir / 'include/android', install_dir: get_option('includedir'))
install_subdir(liblog_dir / 'include/log', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(liblog, name: 'liblog', description: 'Android logging library (host)')
pkg.generate(libbase, name: 'libbase', description: 'Android base library (host)',
  requires: 'liblog')
