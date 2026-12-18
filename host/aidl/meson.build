project('aidl', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++23', 'warning_level=0'])

liblog_dir = get_option('liblog_dir')
libbase_dir = get_option('libbase_dir')
fmtlib_dir = get_option('fmtlib_dir')

fmt_inc = include_directories(fmtlib_dir / 'include')
log_inc = include_directories(liblog_dir / 'include')
base_inc = include_directories(libbase_dir / 'include')
cutils_inc = include_directories(get_option('cutils_include'))

fmtlib = static_library('fmt', fmtlib_dir / 'src/format.cc',
  include_directories: fmt_inc, cpp_args: ['-fno-exceptions'])

liblog = static_library('log',
  files(liblog_dir / 'log_event_list.cpp', liblog_dir / 'log_event_write.cpp',
        liblog_dir / 'logger_name.cpp', liblog_dir / 'logger_read.cpp',
        liblog_dir / 'logger_write.cpp', liblog_dir / 'logprint.cpp',
        liblog_dir / 'properties.cpp'),
  include_directories: [log_inc, base_inc, cutils_inc],
  cpp_args: ['-DLIBLOG_LOG_TAG=1006', '-DSNET_EVENT_LOG_TAG=1397638484',
             '-DANDROID_DEBUGGABLE=0'])

libbase_srcs = []
foreach f : ['chrono_utils', 'cmsg', 'file', 'hex', 'logging', 'mapped_file',
             'parsebool', 'parsenetaddress', 'posix_strerror_r', 'process',
             'properties', 'result', 'stringprintf', 'strings', 'threads',
             'test_utils', 'errors_unix']
  libbase_srcs += libbase_dir / f + '.cpp'
endforeach
libbase = static_library('base', libbase_srcs,
  include_directories: [base_inc, log_inc, fmt_inc],
  cpp_args: ['-D_FILE_OFFSET_BITS=64'])

gtest_dir = get_option('gtest_dir')
gtest_inc = include_directories(gtest_dir / 'include')
gtest = static_library('gtest', gtest_dir / 'src/gtest-all.cc',
  include_directories: [gtest_inc, include_directories(gtest_dir)])

bison = find_program('bison')
flex = find_program('flex')

parser = custom_target('aidl_language_y',
  input: 'aidl_language_y.yy',
  output: ['aidl_language_y.cpp', 'aidl_language_y.h', 'location.hh', 'position.hh'],
  command: [bison, '-d', '-o', '@OUTPUT0@', '--defines=@OUTPUT1@', '@INPUT@'])
lexer = custom_target('aidl_language_l',
  input: 'aidl_language_l.ll',
  output: 'aidl_language_l.cpp',
  command: [flex, '-o', '@OUTPUT@', '@INPUT@'])

aidl_srcs = []
foreach f : ['aidl_checkapi', 'aidl_const_expressions', 'aidl_dumpapi',
             'aidl_language', 'aidl_to_common', 'aidl_to_cpp_common',
             'aidl_to_cpp', 'aidl_to_java', 'aidl_to_ndk', 'aidl_to_rust',
             'aidl_typenames', 'aidl', 'ast_java', 'check_valid', 'code_writer',
             'comments', 'diagnostics', 'generate_aidl_mappings', 'generate_cpp',
             'generate_cpp_analyzer', 'generate_java_binder', 'generate_java',
             'generate_ndk', 'generate_rust', 'import_resolver', 'io_delegate',
             'location', 'logging', 'options', 'parser', 'permission',
             'preprocess', 'main']
  aidl_srcs += f + '.cpp'
endforeach

executable('aidl', aidl_srcs, parser, lexer,
  include_directories: [include_directories('.', 'include'), base_inc, log_inc,
                        fmt_inc, gtest_inc],
  cpp_args: ['-DPLATFORM_SDK_VERSION=37'],
  link_with: [libbase, liblog, fmtlib, gtest],
  install: true)
