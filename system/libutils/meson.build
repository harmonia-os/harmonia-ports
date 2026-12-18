project('libutils', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

inc = include_directories('include', 'binder/include', '../libsystem/include')

libutils = shared_library('utils',
  # libutils_binder
  'binder/Errors.cpp',
  'binder/RefBase.cpp',
  'binder/SharedBuffer.cpp',
  'binder/String16.cpp',
  'binder/String8.cpp',
  'binder/StrongPointer.cpp',
  'binder/Unicode.cpp',
  'binder/VectorImpl.cpp',
  # libutils
  'FileMap.cpp',
  'JenkinsHash.cpp',
  'LightRefBase.cpp',
  'NativeHandle.cpp',
  'Printer.cpp',
  'StopWatch.cpp',
  'SystemClock.cpp',
  'Threads.cpp',
  'Timers.cpp',
  'Tokenizer.cpp',
  'misc.cpp',
  'Trace.cpp',
  'Looper.cpp',
  include_directories: inc,
  cpp_args: [
    '-Wno-exit-time-destructors',
    '-DANDROID_UTILS_REF_BASE_DISABLE_IMPLICIT_CONSTRUCTION',
    '-fvisibility=protected',
  ],
  dependencies: [dependency('liblog'), dependency('libbase'),
                 dependency('libcutils'), dependency('libvndksupport')],
  install: true)

# include/utils holds symlinks into binder/include/utils; install real files.
install_subdir('binder/include/utils', install_dir: get_option('includedir'))
install_subdir('include/utils', install_dir: get_option('includedir'))
install_subdir('../libsystem/include/system', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libutils, name: 'libutils', description: 'Android utility library',
  requires: ['liblog', 'libbase', 'libcutils'])
