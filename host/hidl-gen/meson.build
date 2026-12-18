project('hidl-gen', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

jsoncpp_dir = get_option('jsoncpp_dir')
jsoncpp_inc = include_directories(jsoncpp_dir / 'include')
jsoncpp = static_library('jsoncpp',
  jsoncpp_dir / 'src/lib_json/json_reader.cpp',
  jsoncpp_dir / 'src/lib_json/json_value.cpp',
  jsoncpp_dir / 'src/lib_json/json_writer.cpp',
  include_directories: [jsoncpp_inc, include_directories(jsoncpp_dir / 'src/lib_json')])

base_dep = dependency('libbase')
crypto = meson.get_compiler('cpp').find_library('crypto')

bison = find_program('bison')
flex = find_program('flex')
parser = custom_target('hidl-gen_y',
  input: 'hidl-gen_y.yy',
  output: ['hidl-gen_y.cpp', 'hidl-gen_y.h', 'location.hh', 'position.hh'],
  command: [bison, '-d', '-o', '@OUTPUT0@', '--defines=@OUTPUT1@', '@INPUT@'])
lexer = custom_target('hidl-gen_l',
  input: 'hidl-gen_l.ll',
  output: 'hidl-gen_l.cpp',
  command: [flex, '-o', '@OUTPUT@', '@INPUT@'])

srcs = []
foreach f : [
    # libhidl-gen
    'Annotation', 'ArrayType', 'CompoundType', 'ConstantExpression',
    'DeathRecipientType', 'DocComment', 'EnumType', 'FmqType', 'HandleType',
    'HidlTypeAssertion', 'Interface', 'Location', 'MemoryType', 'Method',
    'NamedType', 'PointerType', 'ScalarType', 'Scope', 'StringType', 'Type',
    'TypeDef', 'VectorType',
    # libhidl-gen-ast
    'AST', 'Coordinator', 'generateCpp', 'generateCppImpl', 'generateDependencies',
    'generateFormattedHidl', 'generateInheritanceHierarchy', 'generateJava',
    'generateJavaImpl', 'generateVts',
    'main',
    # libhidl-gen-utils, libhidl-gen-host-utils, libhidl-gen-hash
    'utils/FQName', 'utils/FqInstance', 'host_utils/Formatter',
    'host_utils/StringHelper', 'hashing/Hash']
  srcs += f + '.cpp'
endforeach

executable('hidl-gen', srcs, parser, lexer,
  include_directories: [include_directories('.', 'utils/include', 'utils/include/hidl-util',
                                           'host_utils/include', 'host_utils/include/hidl-util',
                                           'hashing/include', get_option('hwbinder_include'),
                                           get_option('core_dir') / 'libutils/include',
                                           get_option('core_dir') / 'libutils/binder/include'),
                        jsoncpp_inc],
  dependencies: [base_dep, crypto],
  link_with: jsoncpp,
  cpp_args: ['-Wno-error'],
  install: true)
