project('libbinder_ndk', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

libbinder_ndk = shared_library('binder_ndk',
  'ibinder.cpp', 'libbinder.cpp', 'parcel.cpp', 'stability.cpp', 'status.cpp',
  'persistable_bundle.cpp', 'process.cpp', 'service_manager.cpp', 'binder_rpc.cpp',
  include_directories: include_directories('include_cpp', 'include_ndk',
                                           'include_platform', '../include_private'),
  cpp_args: ['-DBINDER_WITH_KERNEL_IPC'],
  # libbase is linked statically, as upstream does (static_libs: ["libbase"]).
  link_args: ['-Wl,--version-script=' + meson.current_source_dir() / 'libbinder_ndk.map.txt',
              meson.get_external_property('sys_root') / 'usr/lib/libbase.a'],
  dependencies: [dependency('libbinder'), dependency('liblog'), dependency('libutils'),
                 dependency('libbase').partial_dependency(compile_args: true)],
  install: true)

install_subdir('include_ndk/android', install_dir: get_option('includedir'))
install_subdir('include_platform/android', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libbinder_ndk, name: 'libbinder_ndk', description: 'Android binder NDK library')
