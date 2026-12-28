subdir('core')
subdir('io')

test_names = [
  'basic-test',
]

foreach _test : test_names
  test_bin = executable(_test,
    files('@0@.vala'.format(_test)),
    dependencies: libcontacts_dep,
  )

  test(_test, test_bin,
    suite: 'src',
  )
endforeach

test('words-test',
  executable('words-test',
    'words-test.c',
    c_args: '-DGETTEXT_PACKAGE="@0@"'.format(meson.project_name()),
    dependencies: dependency('libadwaita-1'),
  ),
  suite: 'src',
  env: { 'LOCALEDIR': meson.project_build_root() / 'po' },
)

# What happens to a file with contacts that another app opens
open_test = executable('open-test',
  contacts_sources,
  'open-test.vala',
  include_directories: config_h_dir,
  vala_args: contacts_vala_args,
  c_args: contacts_c_args,
  dependencies: contacts_ui_deps,
)
test('open-test',
  open_test,
  depends: [compiled, desktop_file, vcard_parser],
  suite: 'src',
  timeout: 120,
  env: {
    'XDG_DATA_HOME': meson.current_build_dir() / 'open-test-data',
    'XDG_CONFIG_HOME': meson.current_build_dir() / 'open-test-data',
    'GSETTINGS_BACKEND': 'memory',
    # Not the address books of who runs the tests
    'FOLKS_BACKENDS_ALLOWED': 'key-file',
    'FOLKS_PRIMARY_STORE': 'key-file',
    'GSETTINGS_SCHEMA_DIR': meson.project_build_root() / 'src',
    'CONTACTS_TEST_DESKTOP': desktop_file.full_path(),
    'CONTACTS_TEST_PARSER': vcard_parser.full_path(),
    'LOCALEDIR': meson.project_build_root() / 'po',
  },
)

# What a row costs that scrolls by, and whose picture it shows
scroll_test = executable('scroll-test',
  contacts_sources,
  'calls.c',
  'fakes.vala',
  'scroll-test.vala',
  include_directories: config_h_dir,
  vala_args: contacts_vala_args,
  c_args: contacts_c_args,
  dependencies: [contacts_ui_deps, meson.get_compiler('c').find_library('dl', required: false)],
  # Its functions stand in for those of the libraries
  export_dynamic: true,
)
foreach scale : ['1', '2']
  test('scroll-test-' + scale + 'x',
    scroll_test,
    depends: compiled,
    suite: 'src',
    timeout: 300,
    env: {
      'GDK_SCALE': scale,
      'XDG_DATA_HOME': meson.current_build_dir() / 'scroll-test-data-' + scale,
      'XDG_CONFIG_HOME': meson.current_build_dir() / 'scroll-test-data-' + scale,
      'GSETTINGS_BACKEND': 'memory',
      # Not the address books of who runs the tests
      'FOLKS_BACKENDS_ALLOWED': 'key-file',
      'FOLKS_PRIMARY_STORE': 'key-file',
      'GSETTINGS_SCHEMA_DIR': meson.project_build_root() / 'src',
    },
  )
endforeach

if priel_dep.found()
  touch_test = executable('touch-test',
    contacts_sources,
    'fakes.vala',
    'finger.vala',
    'touch-test.vala',
    include_directories: config_h_dir,
    vala_args: contacts_vala_args,
    c_args: contacts_c_args,
    dependencies: contacts_ui_deps,
  )
  touch_test_env = {
    'XDG_DATA_HOME': meson.current_build_dir() / 'touch-test-data',
    'XDG_CONFIG_HOME': meson.current_build_dir() / 'touch-test-data',
    'GSETTINGS_BACKEND': 'memory',
    # Not the address books of who runs the tests
    'FOLKS_BACKENDS_ALLOWED': 'key-file',
    'FOLKS_PRIMARY_STORE': 'key-file',
    'GSETTINGS_SCHEMA_DIR': meson.project_build_root() / 'src',
  }

  test('touch-test',
    touch_test,
    depends: compiled,
    suite: 'src',
    # Toasts stay for 5 seconds
    timeout: 90,
    env: touch_test_env,
  )

  # The same program with a virtual touchscreen: a Mutter of its own that shows
  # nothing, on a bus of its own
  mutter = find_program('mutter', required: false)
  dbus_run_session = find_program('dbus-run-session', required: false)
  if mutter.found() and dbus_run_session.found()
    test('finger-test',
      dbus_run_session,
      args: [
        '--', mutter, '--headless', '--virtual-monitor', '360x780', '--wayland', '--no-x11',
        '--', touch_test,
      ],
      depends: [compiled, touch_test],
      suite: 'src',
      env: touch_test_env + {
        'CONTACTS_TEST_FINGER': '1',
        'GDK_BACKEND': 'wayland',
      },
    )
  endif
endif
