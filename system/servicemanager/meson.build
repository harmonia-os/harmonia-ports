project('servicemanager', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

common = ['Access.cpp', 'ServiceManager.cpp', 'main.cpp']
base_deps = [dependency('libbinder'), dependency('libutils'), dependency('libcutils'),
             dependency('libbase'), dependency('liblog'), dependency('libselinux')]
args = ['-DANDROID_UTILS_REF_BASE_DISABLE_IMPLICIT_CONSTRUCTION', '-DANDROID']

executable('servicemanager', common,
  cpp_args: args,
  dependencies: base_deps + [dependency('libvintf')],
  install: true)

executable('vndservicemanager', common,
  cpp_args: args + ['-DVENDORSERVICEMANAGER=1', '-D__ANDROID_VENDOR__'],
  dependencies: base_deps,
  install: true)

install_data('servicemanager.rc', 'vndservicemanager.rc',
  install_dir: get_option('sysconfdir') / 'init')
