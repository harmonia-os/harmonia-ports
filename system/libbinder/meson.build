project('libbinder', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

aidl_gen = []
foreach f : ['ConnectionInfo', 'IClientCallback', 'IServiceCallback',
             'IServiceManager', 'Service', 'ServiceWithMetadata',
             'ServiceDebugInfo', 'IAccessor']
  aidl_gen += 'gen/src/android/os/' + f + '.cpp'
endforeach

libbinder = shared_library('binder',
  # libbinder_common_defaults
  'Binder.cpp', 'BpBinder.cpp', 'Debug.cpp', 'FdTrigger.cpp',
  'IInterface.cpp', 'IResultReceiver.cpp', 'JavaBBinderBase.cpp',
  'Parcel.cpp', 'ParcelFileDescriptor.cpp', 'RecordedTransaction.cpp',
  'RpcSession.cpp', 'RpcServer.cpp', 'RpcState.cpp', 'RpcTransportRaw.cpp',
  'Stability.cpp', 'Status.cpp', 'TextOutput.cpp', 'Utils.cpp', 'file.cpp',
  # libbinder_android_defaults
  'OS_android.cpp', 'OS_unix_base.cpp', 'PersistableBundle.cpp',
  # libbinder_kernel_defaults
  'BufferedTextOutput.cpp', 'BackendUnifiedServiceManager.cpp',
  'IPCThreadState.cpp', 'IServiceManager.cpp', 'IServiceManagerFFI.cpp',
  'ProcessState.cpp', 'Static.cpp',
  'IPermissionController.cpp', 'PermissionCache.cpp', 'PermissionController.cpp',
  # libbinder
  'IMemory.cpp', 'IShellCallback.cpp', 'LazyServiceRegistrar.cpp',
  'MemoryBase.cpp', 'MemoryDealer.cpp', 'MemoryHeapBase.cpp',
  'ParcelableHolder.cpp',
  aidl_gen,
  include_directories: include_directories('include', 'include_private',
                                           'ndk/include_cpp', 'gen/include'),
  cpp_args: [
    '-DANDROID_BASE_UNIQUE_FD_DISABLE_IMPLICIT_CONVERSION',
    '-DANDROID_UTILS_REF_BASE_DISABLE_IMPLICIT_CONSTRUCTION',
    '-fvisibility=hidden',
    '-DBUILDING_LIBBINDER',
    '-DNO_LIBBINDER_BINDER_OBSERVER',
    '-DBINDER_WITH_KERNEL_IPC',
    '-DLIBBINDER_BPBINDER_DECSTRONG_LAST',
    '-DLIBBINDER_DEFER_BC_REQUEST_FREEZE_NOTIFICATION',
    '-DLIBBINDER_FREEZE_USE_FLUSH_EAGERLY',
  ],
  # libbase is linked statically, as upstream does (static_libs: ["libbase"]).
  link_args: ['-Wl,--version-script=' + meson.current_source_dir() / 'libbinder.map',
              meson.get_external_property('sys_root') / 'usr/lib/libbase.a'],
  dependencies: [dependency('liblog'), dependency('libbase').partial_dependency(compile_args: true), dependency('libcutils'),
                 dependency('libutils'), dependency('libvndksupport')],
  install: true)

install_subdir('include/binder', install_dir: get_option('includedir'))
install_subdir('ndk/include_cpp/android', install_dir: get_option('includedir'))
install_subdir('gen/include/android', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libbinder, name: 'libbinder', description: 'Android binder IPC library',
  requires: ['libutils', 'libcutils', 'libbase', 'liblog'])
