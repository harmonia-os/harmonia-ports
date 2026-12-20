project('libsync', 'c',
  version: '17.0.0',
  default_options: ['warning_level=0'])

libsync = shared_library('sync',
  'sync.c',
  include_directories: include_directories('include'),
  link_args: ['-Wl,--version-script=' + meson.current_source_dir() / 'libsync.map.txt'],
  install: true)

install_subdir('include/sync', install_dir: get_option('includedir'))
install_headers('include/ndk/sync.h', subdir: 'android')
install_headers('include/ndk/sync.h', subdir: 'ndk')

pkg = import('pkgconfig')
pkg.generate(libsync, name: 'libsync', description: 'Android sync fence library')
