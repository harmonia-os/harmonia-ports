project('liblog', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=c++20', 'warning_level=0'])

libbase_inc = get_option('libbase_include')
core_dir = get_option('core_dir')

liblog = shared_library('log',
  'log_event_list.cpp',
  'log_event_write.cpp',
  'logger_name.cpp',
  'logger_read.cpp',
  'logger_write.cpp',
  'logprint.cpp',
  'properties.cpp',
  'event_tag_map.cpp',
  'log_time.cpp',
  'pmsg_reader.cpp',
  'pmsg_writer.cpp',
  'logd_reader.cpp',
  'logd_writer.cpp',
  include_directories: include_directories('include', libbase_inc,
    core_dir / 'libcutils/include', core_dir / 'libutils/include',
    core_dir / 'libsystem/include'),
  cpp_args: [
    '-DLIBLOG_LOG_TAG=1006',
    '-DSNET_EVENT_LOG_TAG=1397638484',
    '-DANDROID_DEBUGGABLE=0',
  ],
  link_args: ['-Wl,--version-script=' + meson.current_source_dir() / 'liblog.map.txt'],
  install: true)

install_subdir('include/android', install_dir: get_option('includedir'))
install_subdir('include/log', install_dir: get_option('includedir'))
install_subdir('include/private', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(liblog, name: 'liblog', description: 'Android logging library')
