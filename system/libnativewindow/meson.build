project('libnativewindow', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=c++20', 'warning_level=0'])

libcutils = dependency('libcutils')
liblog = dependency('liblog')

libnativewindow = shared_library('nativewindow',
  'nativewindow_compat.cpp',
  include_directories: include_directories(
    'include',
    '../arect/include',
    '../nativebase/include',
  ),
  dependencies: [libcutils, liblog],
  install: true)

install_subdir('include/android', install_dir: get_option('includedir'))
install_subdir('include/system', install_dir: get_option('includedir'))
install_subdir('include/vndk', install_dir: get_option('includedir'))
install_subdir('../arect/include/android', install_dir: get_option('includedir'))
install_subdir('../nativebase/include/nativebase', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libnativewindow, name: 'libnativewindow', description: 'Android native window LLNDK library')
