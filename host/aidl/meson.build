project('aidl', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++23', 'warning_level=0'])

base_dep = dependency('libbase')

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
  include_directories: [include_directories('.', 'include'), gtest_inc],
  cpp_args: ['-DPLATFORM_SDK_VERSION=37'],
  link_with: gtest,
  dependencies: base_dep,
  install: true)
