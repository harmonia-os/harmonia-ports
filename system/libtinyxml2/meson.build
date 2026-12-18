project('libtinyxml2', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

libtinyxml2 = shared_library('tinyxml2', 'tinyxml2.cpp',
  cpp_args: ['-DDEBUG', '-DANDROID_NDK', '-Wno-implicit-fallthrough'],
  dependencies: dependency('liblog'),
  install: true)

install_headers('tinyxml2.h')

pkg = import('pkgconfig')
pkg.generate(libtinyxml2, name: 'libtinyxml2', description: 'TinyXML-2 XML parser')
