project('libvintf', 'cpp',
  version: '17.0.0',
  default_options: ['cpp_std=gnu++20', 'warning_level=0'])

kver_dir = get_option('kver_dir')
apex_dir = get_option('apex_dir')

deps = [dependency('liblog'), dependency('libbase'), dependency('libselinux'),
        dependency('libtinyxml2'), dependency('zlib')]

inc = include_directories('include', '.', 'include/vintf', kver_dir / 'include',
                          apex_dir, get_option('aidl_metadata_include'),
                          get_option('hidl_metadata_include'))

libvintf = shared_library('vintf',
  'parse_string.cpp', 'parse_xml.cpp', 'Apex.cpp', 'CompatibilityMatrix.cpp',
  'FileSystem.cpp', 'FQName.cpp', 'FqInstance.cpp', 'HalManifest.cpp',
  'HalInterface.cpp', 'KernelConfigTypedValue.cpp', 'KernelInfo.cpp',
  'RuntimeInfo.cpp', 'ManifestHal.cpp', 'ManifestInstance.cpp', 'MatrixHal.cpp',
  'MatrixInstance.cpp', 'MatrixKernel.cpp', 'PropertyFetcher.cpp', 'Regex.cpp',
  'SystemSdk.cpp', 'TransportArch.cpp', 'VintfObject.cpp', 'XmlFile.cpp',
  'utils.cpp', 'RuntimeInfo-target.cpp',
  # libkernelconfigs
  'KernelConfigs.cpp', 'KernelConfigParser.cpp',
  # libkver
  kver_dir / 'kernel_release.cpp', kver_dir / 'kmi_version.cpp', kver_dir / 'utils.cpp',
  # apex-info-list-tinyxml
  apex_dir / 'com_android_apex.cpp',
  include_directories: inc,
  cpp_args: ['-DLIBVINTF_TARGET', '-DANDROID'],
  dependencies: deps,
  install: true)

install_subdir('include/vintf', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libvintf, name: 'libvintf', description: 'Android VINTF library',
  requires: ['libbase', 'liblog'])

# Exported with libvintf (libaidlmetadata_headers, libhidlmetadata_headers).
install_subdir(get_option('aidl_metadata_include') / 'aidl', install_dir: get_option('includedir'))
install_subdir(get_option('hidl_metadata_include') / 'hidl', install_dir: get_option('includedir'))
