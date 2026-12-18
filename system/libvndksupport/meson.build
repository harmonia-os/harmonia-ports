project('libvndksupport', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

libvndksupport = shared_library('vndksupport',
  'linker.cpp',
  include_directories: include_directories('include/vndksupport'),
  dependencies: dependency('liblog'),
  link_args: ['-ldl_android',
    '-Wl,--version-script=' + meson.current_source_dir() / 'libvndksupport.map.txt'],
  install: true)

install_subdir('include/vndksupport', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libvndksupport, name: 'libvndksupport',
  description: 'Android vendor namespace library loader')
