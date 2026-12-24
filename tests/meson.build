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

if priel_dep.found()
  test('touch-test',
    executable('touch-test',
      contacts_sources,
      'touch-test.vala',
      include_directories: config_h_dir,
      vala_args: contacts_vala_args,
      c_args: contacts_c_args,
      dependencies: contacts_ui_deps,
    ),
    depends: compiled,
    suite: 'src',
    # Toasts stay for 5 seconds
    timeout: 90,
    env: {
      'XDG_DATA_HOME': meson.current_build_dir() / 'touch-test-data',
      'XDG_CONFIG_HOME': meson.current_build_dir() / 'touch-test-data',
      'GSETTINGS_BACKEND': 'memory',
      # Not the address books of who runs the tests
      'FOLKS_BACKENDS_ALLOWED': 'key-file',
      'FOLKS_PRIMARY_STORE': 'key-file',
      'GSETTINGS_SCHEMA_DIR': meson.project_build_root() / 'src',
    },
  )
endif
