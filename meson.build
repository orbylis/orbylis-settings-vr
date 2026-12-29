project(
    'vr',
    'vala', 'c',
    version: '27.0'
)

gettext_name = 'org.orbylis.settings.' + meson.project_name()
i18n = import('i18n')

prefix = get_option('prefix')
datadir = join_paths(prefix, get_option('datadir'))
libdir = join_paths(prefix, get_option('libdir'))

add_project_arguments(
    '-DGETTEXT_PACKAGE="@0@"'.format(gettext_name),
    '-DG_LOG_DOMAIN="@0@"'.format(gettext_name),
    language:'c'
)

config_data = configuration_data()
config_data.set_quoted('LOCALEDIR', join_paths(get_option('prefix'), get_option('localedir')))
config_data.set_quoted('GETTEXT_PACKAGE', gettext_name)
config_file = configure_file(
    input: 'src/Config.vala.in',
    output: '@BASENAME@',
    configuration: config_data
)

subdir('data')
subdir('src')
subdir('po')

# The plug's own sources, built into programs that run them
test_support = files('tests' / 'TestCase.vala', 'tests' / 'common.vala')
test_env = [
    'G_TEST_SRCDIR=' + meson.current_source_dir(),
    'GSETTINGS_BACKEND=memory',
    'LANGUAGE=C'
]

test('headset', executable(
    'test-headset',
    files('src' / 'Headset.vala', 'tests' / 'headset-test.vala'), test_support, config_file,
    dependencies: plug_deps,
    build_by_default: false
), env: test_env)

# Skipped without a display
test('page', executable(
    'test-page',
    plug_files, config_file, test_support, files('tests' / 'page-test.vala'),
    dependencies: plug_deps,
    build_by_default: false
), env: test_env, timeout: 120)
