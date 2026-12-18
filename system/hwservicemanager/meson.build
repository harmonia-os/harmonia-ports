project('hwservicemanager', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

hidl_utils = get_option('hidl_utils_dir')

executable('hwservicemanager',
  'service.cpp',
  # libhwservicemanager
  'AccessControl.cpp', 'HidlService.cpp', 'ServiceManager.cpp', 'Vintf.cpp',
  # libtokenmanager
  'TokenManager.cpp',
  # android.hidl.token@1.0
  'gen/android/hidl/token/1.0/TokenManagerAll.cpp',
  # libhidl-gen-utils
  hidl_utils / 'FQName.cpp', hidl_utils / 'FqInstance.cpp',
  include_directories: include_directories('gen', hidl_utils / 'include',
                                           hidl_utils / 'include/hidl-util'),
  dependencies: [dependency('libhidlbase'), dependency('libvintf'),
                 dependency('libselinux'), dependency('libcrypto'),
                 dependency('libutils'), dependency('libcutils'),
                 dependency('libbase'), dependency('liblog')],
  install: true)

install_data('hwservicemanager.rc', install_dir: get_option('sysconfdir') / 'init')
install_data('hwservicemanager.xml', install_dir: get_option('sysconfdir') / 'vintf/manifest')
