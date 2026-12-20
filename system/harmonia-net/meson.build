project('harmonia-net', 'cpp',
  version: '0.1.0',
  default_options: ['cpp_std=c++20', 'warning_level=0'])

libbase = dependency('libbase')
libcutils = dependency('libcutils')
liblog = dependency('liblog')
libbinder_ndk = dependency('libbinder_ndk')

executable('harmonia-netd',
  'harmonia_netd.cpp',
  dependencies: [libbase, libcutils, liblog, libbinder_ndk],
  install: true,
  install_dir: '/system/bin')

executable('harmonia-net-ctl',
  'harmonia_net_ctl.cpp',
  install: true,
  install_dir: '/system/bin')
