project('libselinux', 'c', 'cpp',
  version: '17.0.0',
  default_options: ['c_std=gnu11', 'cpp_std=gnu++20', 'warning_level=0'])

plp_dir = get_option('plp_dir')

srcs = []
foreach f : ['android/android', 'android/android_seapp', 'android/android_device',
             'avc', 'avc_internal', 'avc_sidtab', 'booleans', 'callbacks',
             'canonicalize_context', 'checkAccess', 'check_context', 'compute_av',
             'compute_create', 'compute_member', 'context', 'deny_unknown',
             'disable', 'enabled', 'fgetfilecon', 'freecon', 'fsetfilecon',
             'get_initial_context', 'getenforce', 'getfilecon', 'getpeercon',
             'hashtab', 'init', 'label', 'label_backends_android', 'label_file',
             'label_support', 'lgetfilecon', 'load_policy', 'lsetfilecon',
             'mapping', 'matchpathcon', 'policyvers', 'procattr', 'regex',
             'reject_unknown', 'selinux_internal', 'sestatus', 'setenforce',
             'setfilecon', 'setrans_client', 'sha1', 'stringrep']
  srcs += 'src/' + f + '.c'
endforeach

flags = [
  '-DNO_PERSISTENTLY_STORED_PATTERNS', '-DDISABLE_SETRANS', '-DDISABLE_BOOL',
  '-D_GNU_SOURCE', '-DNO_MEDIA_BACKEND', '-DNO_X_BACKEND', '-DNO_DB_BACKEND',
  '-DUSE_PCRE2', '-DAUDITD_LOG_TAG=1003', '-DHAVE_STRLCPY', '-DHAVE_REALLOCARRAY',
  '-DSELINUX_FLAGS_DATA_DATA_IGNORE', '-DPCRE2_CODE_UNIT_WIDTH=8', '-DANDROID',
]

libselinux = shared_library('selinux', srcs, plp_dir / 'packagelistparser.cpp',
  include_directories: include_directories('include', 'src', '../libsepol/include', plp_dir / 'include'),
  c_args: flags,
  cpp_args: flags,
  link_args: ['-Wl,--version-script=' + meson.current_source_dir() / 'exported.map.txt'],
  dependencies: [dependency('liblog'), dependency('libbase'), dependency('libcutils'),
                 dependency('libpcre2-8')],
  install: true)

install_subdir('include/selinux', install_dir: get_option('includedir'))

pkg = import('pkgconfig')
pkg.generate(libselinux, name: 'libselinux', description: 'SELinux library')
