project('libcutils', 'c', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

async_safe_dir = get_option('async_safe_dir')
inc = include_directories('include', '../libprocessgroup/include')

async_safe = static_library('async_safe',
  async_safe_dir / 'async_safe_log.cpp',
  include_directories: include_directories(async_safe_dir / 'include', async_safe_dir / '..'),
  pic: true)

libcutils = shared_library('cutils',
  # libcutils_sockets
  'sockets.cpp',
  'android_get_control_file.cpp',
  'socket_inaddr_any_server_unix.cpp',
  'socket_local_client_unix.cpp',
  'socket_local_server_unix.cpp',
  'socket_network_client_unix.cpp',
  'sockets_utils.cpp',
  'sockets_unix.cpp',
  # libcutils
  'config_utils.cpp',
  'iosched_policy.cpp',
  'load_file.cpp',
  'native_handle.cpp',
  'properties.cpp',
  'record_stream.cpp',
  'strlcpy.c',
  'canned_fs_config.cpp',
  'fs_config.cpp',
  'fs.cpp',
  'hashmap.cpp',
  'multiuser.cpp',
  'str_parms.cpp',
  'android_reboot.cpp',
  'ashmem-dev.cpp',
  'klog.cpp',
  'partition_utils.cpp',
  'qtaguid.cpp',
  'trace-dev.cpp',
  'uevent.cpp',
  include_directories: [inc, include_directories(async_safe_dir / 'include')],
  c_args: ['-Wno-exit-time-destructors'],
  cpp_args: ['-Wno-exit-time-destructors'],
  dependencies: [dependency('liblog'), dependency('libbase')],
  link_with: async_safe,
  install: true)

install_subdir('include/cutils', install_dir: get_option('includedir'))
install_subdir('include/private', install_dir: get_option('includedir'))
install_subdir('../libprocessgroup/include/processgroup', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libcutils, name: 'libcutils', description: 'Android C utility library',
  requires: ['liblog', 'libbase'])
