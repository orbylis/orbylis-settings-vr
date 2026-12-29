i18n.merge_file(
    input: 'vr.metainfo.xml.in',
    output: 'org.orbylis.settings.vr.metainfo.xml',
    po_dir: meson.source_root () / 'po' / 'extra',
    install_dir: datadir / 'metainfo',
    install: true
)

libexecdir = prefix / get_option('libexecdir')

install_data(
    '../src/orbylis-vr-server',
    '../src/orbylis-vr-devices',
    '../src/orbylis-vr-device-added',
    install_dir: libexecdir,
    install_mode: 'rwxr-xr-x'
)

configure_file(
    input: 'orbylis-vr-server.service',
    output: 'orbylis-vr-server.service',
    configuration: {'libexecdir': libexecdir},
    install_dir: prefix / 'lib' / 'systemd' / 'user'
)

# Wanted by the devices themselves (the udev rule of the OS)
configure_file(
    input: 'orbylis-vr-device-added.service',
    output: 'orbylis-vr-device-added.service',
    configuration: {'libexecdir': libexecdir},
    install_dir: prefix / 'lib' / 'systemd' / 'user'
)

install_data(
    'icons' / 'vr.svg',
    rename: 'org.orbylis.settings.vr.svg',
    install_dir: datadir / 'icons' / 'hicolor' / 'scalable' / 'devices'
)
