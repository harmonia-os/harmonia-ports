project('libhidlbase', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

hwbinder_dir = get_option('hwbinder_dir')

hwbinder_srcs = []
foreach f : ['Binder', 'BpHwBinder', 'BufferedTextOutput', 'Debug', 'IInterface',
             'IPCThreadState', 'Parcel', 'ProcessState', 'Static', 'TextOutput', 'Utils']
  hwbinder_srcs += hwbinder_dir / f + '.cpp'
endforeach

gen_srcs = [
  'gen/android/hidl/base/1.0/BaseAll.cpp',
  'gen/android/hidl/base/1.0/types.cpp',
  'gen/android/hidl/manager/1.0/ServiceManagerAll.cpp',
  'gen/android/hidl/manager/1.0/ServiceNotificationAll.cpp',
  'gen/android/hidl/manager/1.1/ServiceManagerAll.cpp',
  'gen/android/hidl/manager/1.2/ServiceManagerAll.cpp',
  'gen/android/hidl/manager/1.2/ClientCallbackAll.cpp',
]

libhidlbase = shared_library('hidlbase',
  'base/HidlInternal.cpp', 'base/HidlSupport.cpp', 'base/Status.cpp',
  'base/TaskRunner.cpp',
  'transport/HidlBinderSupport.cpp', 'transport/HidlLazyUtils.cpp',
  'transport/HidlPassthroughSupport.cpp', 'transport/HidlTransportSupport.cpp',
  'transport/HidlTransportUtils.cpp', 'transport/LegacySupport.cpp',
  'transport/ServiceManagement.cpp', 'transport/Static.cpp',
  gen_srcs, hwbinder_srcs,
  include_directories: include_directories('base/include', 'transport/include', 'gen',
                                           hwbinder_dir / 'include',
                                           get_option('fmq_include')),
  dependencies: [dependency('libbase'), dependency('liblog'), dependency('libcutils'),
                 dependency('libutils'), dependency('libvndksupport')],
  install: true)

foreach d : ['base/include/hidl', 'transport/include/hidl', 'gen/android',
             hwbinder_dir / 'include/hwbinder', get_option('fmq_include') / 'fmq']
  install_subdir(d, install_dir: get_option('includedir'))
endforeach

pkg = import('pkgconfig')
pkg.generate(libhidlbase, name: 'libhidlbase', description: 'Android HIDL runtime',
  requires: ['libbase', 'libutils', 'libcutils', 'liblog'])
