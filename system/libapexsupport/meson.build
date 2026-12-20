project('libapexsupport', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=c++20', 'warning_level=0'])

liblog = dependency('liblog')

libapexsupport = shared_library('apexsupport',
  'apexsupport.cpp',
  'apexinfo.cpp',
  include_directories: include_directories('include'),
  dependencies: [liblog],
  link_args: ['-ldl_android'],
  install: true)

install_subdir('include/android', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libapexsupport, name: 'libapexsupport', description: 'Android APEX support library')
