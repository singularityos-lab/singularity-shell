project('singularity-shell', 'c',
  version: '0.1.0',
  default_options: ['buildtype=release', 'strip=true'],
)
add_project_arguments('-DGETTEXT_PACKAGE="singularity-desktop"', language: 'c')
add_project_arguments('-D_GNU_SOURCE', language: 'c')
add_project_arguments([
  '-DSINGULARITY_SHELL_LIBEXECDIR="@0@"'.format(get_option('prefix') / get_option('libexecdir')),
  '-DSINGULARITY_SHELL_DATADIR="@0@"'.format(get_option('prefix') / get_option('datadir')),
], language: 'c')
add_project_arguments([
  '-DGNOME_DESKTOP_USE_UNSTABLE_API',
], language: 'c')

if get_option('buildtype').startswith('release')
  add_project_arguments(['-ffunction-sections', '-fdata-sections'], language: 'c')
endif

cc = meson.get_compiler('c')

loginui_dep = dependency('singularity-loginui',
  fallback: ['singularity-loginui', 'loginui_dep']
)

wayland_scanner = find_program('wayland-scanner')

sc_proto_xml = 'protocols/wlr-screencopy-unstable-v1.xml'
sc_proto_c = custom_target(
  'wlr-screencopy-unstable-v1-protocol.c',
  output: 'wlr-screencopy-unstable-v1-protocol.c',
  input: sc_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
sc_proto_h = custom_target(
  'wlr-screencopy-unstable-v1-client-protocol.h',
  output: 'wlr-screencopy-unstable-v1-client-protocol.h',
  input: sc_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)
xo_proto_xml = 'protocols/xdg-output-unstable-v1.xml'
xo_proto_c = custom_target(
  'xdg-output-unstable-v1-protocol.c',
  output: 'xdg-output-unstable-v1-protocol.c',
  input: xo_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
xo_proto_h = custom_target(
  'xdg-output-unstable-v1-client-protocol.h',
  output: 'xdg-output-unstable-v1-client-protocol.h',
  input: xo_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)
eftl_proto_xml = 'protocols/ext-foreign-toplevel-list-v1.xml'
eftl_proto_c = custom_target(
  'ext-foreign-toplevel-list-v1-protocol.c',
  output: 'ext-foreign-toplevel-list-v1-protocol.c',
  input: eftl_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
eftl_proto_h = custom_target(
  'ext-foreign-toplevel-list-v1-client-protocol.h',
  output: 'ext-foreign-toplevel-list-v1-client-protocol.h',
  input: eftl_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)
eis_proto_xml = 'protocols/ext-image-capture-source-v1.xml'
eis_proto_c = custom_target(
  'ext-image-capture-source-v1-protocol.c',
  output: 'ext-image-capture-source-v1-protocol.c',
  input: eis_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
eis_proto_h = custom_target(
  'ext-image-capture-source-v1-client-protocol.h',
  output: 'ext-image-capture-source-v1-client-protocol.h',
  input: eis_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)
eic_proto_xml = 'protocols/ext-image-copy-capture-v1.xml'
eic_proto_c = custom_target(
  'ext-image-copy-capture-v1-protocol.c',
  output: 'ext-image-copy-capture-v1-protocol.c',
  input: eic_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
eic_proto_h = custom_target(
  'ext-image-copy-capture-v1-client-protocol.h',
  output: 'ext-image-copy-capture-v1-client-protocol.h',
  input: eic_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)
sl_proto_xml = 'protocols/ext-session-lock-v1.xml'
sl_proto_c = custom_target(
  'ext-session-lock-v1-protocol.c',
  output: 'ext-session-lock-v1-protocol.c',
  input: sl_proto_xml,
  command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
)
sl_proto_h = custom_target(
  'ext-session-lock-v1-client-protocol.h',
  output: 'ext-session-lock-v1-client-protocol.h',
  input: sl_proto_xml,
  command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
)

if get_option('legacy_vala')
  add_languages('vala', native: false)
  add_project_arguments([
    '--vapidir', join_paths(meson.current_source_dir(), 'legacy/src/vapi'),
    '--vapidir', join_paths(meson.current_source_dir(), 'legacy/src/wayland'),
    '--pkg=posix',
    '--pkg=poppler-glib',
    '--pkg=gtksourceview-5',
  ], language: 'vala')

  wl_proto_xml = 'protocols/wlr-foreign-toplevel-management-unstable-v1.xml'
  wl_proto_c = custom_target(
    'wlr-foreign-toplevel-management-unstable-v1-protocol.c',
    output: 'wlr-foreign-toplevel-management-unstable-v1-protocol.c',
    input: wl_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  wl_proto_h = custom_target(
    'wlr-foreign-toplevel-management-unstable-v1-client-protocol.h',
    output: 'wlr-foreign-toplevel-management-unstable-v1-client-protocol.h',
    input: wl_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  om_proto_xml = 'protocols/wlr-output-management-unstable-v1.xml'
  om_proto_c = custom_target(
    'wlr-output-management-unstable-v1-protocol.c',
    output: 'wlr-output-management-unstable-v1-protocol.c',
    input: om_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  om_proto_h = custom_target(
    'wlr-output-management-unstable-v1-client-protocol.h',
    output: 'wlr-output-management-unstable-v1-client-protocol.h',
    input: om_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  ws_proto_xml = 'protocols/ext-workspace-v1.xml'
  ws_proto_c = custom_target(
    'ext-workspace-v1-protocol.c',
    output: 'ext-workspace-v1-protocol.c',
    input: ws_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  ws_proto_h = custom_target(
    'ext-workspace-v1-client-protocol.h',
    output: 'ext-workspace-v1-client-protocol.h',
    input: ws_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  sp_proto_xml = 'protocols/singularity-preview-unstable-v1.xml'
  sp_proto_c = custom_target(
    'singularity-preview-unstable-v1-protocol.c',
    output: 'singularity-preview-unstable-v1-protocol.c',
    input: sp_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  sp_proto_h = custom_target(
    'singularity-preview-unstable-v1-client-protocol.h',
    output: 'singularity-preview-unstable-v1-client-protocol.h',
    input: sp_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  stg_proto_xml = 'protocols/singularity-stage-unstable-v1.xml'
  stg_proto_c = custom_target(
    'singularity-stage-unstable-v1-protocol.c',
    output: 'singularity-stage-unstable-v1-protocol.c',
    input: stg_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  stg_proto_h = custom_target(
    'singularity-stage-unstable-v1-client-protocol.h',
    output: 'singularity-stage-unstable-v1-client-protocol.h',
    input: stg_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  proc_proto_xml = 'protocols/singularity-process-unstable-v1.xml'
  proc_proto_c = custom_target(
    'singularity-process-unstable-v1-protocol.c',
    output: 'singularity-process-unstable-v1-protocol.c',
    input: proc_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  proc_proto_h = custom_target(
    'singularity-process-unstable-v1-client-protocol.h',
    output: 'singularity-process-unstable-v1-client-protocol.h',
    input: proc_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  mo_proto_xml = 'protocols/singularity-motion-unstable-v1.xml'
  mo_proto_c = custom_target(
    'singularity-motion-unstable-v1-protocol.c',
    output: 'singularity-motion-unstable-v1-protocol.c',
    input: mo_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  mo_proto_h = custom_target(
    'singularity-motion-unstable-v1-client-protocol.h',
    output: 'singularity-motion-unstable-v1-client-protocol.h',
    input: mo_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  proj_proto_xml = 'protocols/singularity-projection-unstable-v1.xml'
  proj_proto_c = custom_target(
    'singularity-projection-unstable-v1-protocol.c',
    output: 'singularity-projection-unstable-v1-protocol.c',
    input: proj_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  proj_proto_h = custom_target(
    'singularity-projection-unstable-v1-client-protocol.h',
    output: 'singularity-projection-unstable-v1-client-protocol.h',
    input: proj_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  pip_proto_xml = 'protocols/singularity-pip-unstable-v1.xml'
  pip_proto_c = custom_target(
    'singularity-pip-unstable-v1-protocol.c',
    output: 'singularity-pip-unstable-v1-protocol.c',
    input: pip_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  pip_proto_h = custom_target(
    'singularity-pip-unstable-v1-client-protocol.h',
    output: 'singularity-pip-unstable-v1-client-protocol.h',
    input: pip_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  gc_proto_xml = 'protocols/wlr-gamma-control-unstable-v1.xml'
  gc_proto_c = custom_target(
    'wlr-gamma-control-unstable-v1-protocol.c',
    output: 'wlr-gamma-control-unstable-v1-protocol.c',
    input: gc_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  gc_proto_h = custom_target(
    'wlr-gamma-control-unstable-v1-client-protocol.h',
    output: 'wlr-gamma-control-unstable-v1-client-protocol.h',
    input: gc_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  st_proto_xml = 'protocols/singularity-tiling-unstable-v1.xml'
  st_proto_c = custom_target(
    'singularity-tiling-unstable-v1-protocol.c',
    output: 'singularity-tiling-unstable-v1-protocol.c',
    input: st_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  st_proto_h = custom_target(
    'singularity-tiling-unstable-v1-client-protocol.h',
    output: 'singularity-tiling-unstable-v1-client-protocol.h',
    input: st_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  sg_proto_xml = 'protocols/singularity-gesture-unstable-v1.xml'
  sg_proto_c = custom_target(
    'singularity-gesture-unstable-v1-protocol.c',
    output: 'singularity-gesture-unstable-v1-protocol.c',
    input: sg_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  sg_proto_h = custom_target(
    'singularity-gesture-unstable-v1-client-protocol.h',
    output: 'singularity-gesture-unstable-v1-client-protocol.h',
    input: sg_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )

  vk_proto_xml = 'protocols/virtual-keyboard-unstable-v1.xml'
  vk_proto_c = custom_target(
    'virtual-keyboard-unstable-v1-protocol.c',
    output: 'virtual-keyboard-unstable-v1-protocol.c',
    input: vk_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  vk_proto_h = custom_target(
    'virtual-keyboard-unstable-v1-client-protocol.h',
    output: 'virtual-keyboard-unstable-v1-client-protocol.h',
    input: vk_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  vp_proto_xml = 'protocols/wlr-virtual-pointer-unstable-v1.xml'
  vp_proto_c = custom_target(
    'wlr-virtual-pointer-unstable-v1-protocol.c',
    output: 'wlr-virtual-pointer-unstable-v1-protocol.c',
    input: vp_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  vp_proto_h = custom_target(
    'wlr-virtual-pointer-unstable-v1-client-protocol.h',
    output: 'wlr-virtual-pointer-unstable-v1-client-protocol.h',
    input: vp_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  dc_proto_xml = 'protocols/ext-data-control-v1.xml'
  dc_proto_c = custom_target(
    'ext-data-control-v1-protocol.c',
    output: 'ext-data-control-v1-protocol.c',
    input: dc_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  dc_proto_h = custom_target(
    'ext-data-control-v1-client-protocol.h',
    output: 'ext-data-control-v1-client-protocol.h',
    input: dc_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  im_proto_xml = 'protocols/input-method-unstable-v2.xml'
  im_proto_c = custom_target(
    'input-method-unstable-v2-protocol.c',
    output: 'input-method-unstable-v2-protocol.c',
    input: im_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  im_proto_h = custom_target(
    'input-method-unstable-v2-client-protocol.h',
    output: 'input-method-unstable-v2-client-protocol.h',
    input: im_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  idle_proto_xml = 'protocols/ext-idle-notify-v1.xml'
  idle_proto_c = custom_target(
    'ext-idle-notify-v1-protocol.c',
    output: 'ext-idle-notify-v1-protocol.c',
    input: idle_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  idle_proto_h = custom_target(
    'ext-idle-notify-v1-client-protocol.h',
    output: 'ext-idle-notify-v1-client-protocol.h',
    input: idle_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  op_proto_xml = 'protocols/wlr-output-power-management-unstable-v1.xml'
  op_proto_c = custom_target(
    'wlr-output-power-management-unstable-v1-protocol.c',
    output: 'wlr-output-power-management-unstable-v1-protocol.c',
    input: op_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  op_proto_h = custom_target(
    'wlr-output-power-management-unstable-v1-client-protocol.h',
    output: 'wlr-output-power-management-unstable-v1-client-protocol.h',
    input: op_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )

  pulse_proto_xml = 'protocols/singularity-pulse-unstable-v1.xml'
  pulse_proto_c = custom_target(
    'singularity-pulse-unstable-v1-protocol.c',
    output: 'singularity-pulse-unstable-v1-protocol.c',
    input: pulse_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  pulse_proto_h = custom_target(
    'singularity-pulse-unstable-v1-client-protocol.h',
    output: 'singularity-pulse-unstable-v1-client-protocol.h',
    input: pulse_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )

  kh_proto_xml = 'protocols/singularity-key-hold-unstable-v1.xml'
  kh_proto_c = custom_target(
    'singularity-key-hold-unstable-v1-protocol.c',
    output: 'singularity-key-hold-unstable-v1-protocol.c',
    input: kh_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  kh_proto_h = custom_target(
    'singularity-key-hold-unstable-v1-client-protocol.h',
    output: 'singularity-key-hold-unstable-v1-client-protocol.h',
    input: kh_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )

  sb_proto_xml = 'protocols/singularity-brightness-unstable-v1.xml'
  sb_proto_c = custom_target(
    'singularity-brightness-unstable-v1-protocol.c',
    output: 'singularity-brightness-unstable-v1-protocol.c',
    input: sb_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  sb_proto_h = custom_target(
    'singularity-brightness-unstable-v1-client-protocol.h',
    output: 'singularity-brightness-unstable-v1-client-protocol.h',
    input: sb_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )

  pace_proto_xml = 'protocols/singularity-pacing-unstable-v1.xml'
  pace_proto_c = custom_target(
    'singularity-pacing-unstable-v1-protocol.c',
    output: 'singularity-pacing-unstable-v1-protocol.c',
    input: pace_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  pace_proto_h = custom_target(
    'singularity-pacing-unstable-v1-client-protocol.h',
    output: 'singularity-pacing-unstable-v1-client-protocol.h',
    input: pace_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )

  snap_proto_xml = 'protocols/singularity-snap-unstable-v1.xml'
  snap_proto_c = custom_target(
    'singularity-snap-unstable-v1-protocol.c',
    output: 'singularity-snap-unstable-v1-protocol.c',
    input: snap_proto_xml,
    command: [wayland_scanner, 'private-code', '@INPUT@', '@OUTPUT@']
  )
  snap_proto_h = custom_target(
    'singularity-snap-unstable-v1-client-protocol.h',
    output: 'singularity-snap-unstable-v1-client-protocol.h',
    input: snap_proto_xml,
    command: [wayland_scanner, 'client-header', '@INPUT@', '@OUTPUT@']
  )
  subdir('legacy')
elif get_option('binary')
  foundationc = find_program('foundationc')
  headers = run_command('pkg-config', '--cflags-only-I', 'sit-1',
    'gio-unix-2.0', 'gdk-pixbuf-2.0', check: true).stdout().strip()
  build_env = environment()
  build_env.prepend('CPATH', headers.replace('-I', '').replace(' ', ':'))
  foreach program : [
    ['shell', 'desktop', 'bindir'],
    ['keyboardreset', 'keyboard-reset', 'bindir'],
    ['regionpicker', 'region-picker', 'bindir'],
    ['fancontrol', 'fan-control', 'bindir'],
    ['markup', 'markup', 'bindir'],
    ['profiles', 'profiles', 'libexecdir'],
    ['recorder', 'recorder', 'bindir'],
  ]
    name = 'singularity-' + program[1]
    run_command('foundation', 'package', 'prepare', meson.current_source_dir(), check: true)
    built = custom_target(name,
      output: name,
      command: [foundationc, 'build', meson.current_source_dir() / program[0],
                '--backend', 'llvm', '-o', '@OUTPUT@'],
      env: build_env,
      build_always_stale: true,
      install: true,
      install_dir: get_option(program[2]),
    )
    if program[0] == 'shell'
      custom_target('singularity-wallpaper-import',
        input: built,
        output: 'singularity-wallpaper-import',
        command: ['ln', '-f', '@INPUT@', '@OUTPUT@'],
        install: true,
        install_dir: get_option('libexecdir'),
      )
    endif
  endforeach
endif

i18n = import('i18n')
subdir('po')
subdir('native/lockscreen')

install_data('data/aegis/aegis-alert.wav',
  install_dir: get_option('datadir') / 'singularity' / 'sounds')
install_data('data/dictation/dictation-models.json',
  install_dir: get_option('datadir') / 'singularity')
install_data('data/dictation/singularity-dictation-vosk',
  install_dir: get_option('libexecdir'),
  install_mode: 'rwxr-xr-x')

install_data('data/markup/dev.sinty.markup.desktop',
  install_dir: get_option('datadir') / 'applications')

executable('singularity-screenshot',
  sources: ['native/tools/screenshot/main.c', sc_proto_c, sc_proto_h, xo_proto_c, xo_proto_h,
            eftl_proto_c, eftl_proto_h, eis_proto_c, eis_proto_h, eic_proto_c, eic_proto_h],
  dependencies: [
    dependency('wayland-client'),
    dependency('libpng'),
  ],
  include_directories: [include_directories('.')],
  install: true
)

profiles_conf = configuration_data()
profiles_conf.set('LIBEXECDIR', get_option('prefix') / get_option('libexecdir'))
configure_file(
  input: 'data/profiles/dev.sinty.Profiles.service.in',
  output: 'dev.sinty.Profiles.service',
  configuration: profiles_conf,
  install_dir: get_option('datadir') / 'dbus-1' / 'services',
)

fan_control_conf = configuration_data()
fan_control_conf.set('bindir', get_option('prefix') / get_option('bindir'))
fan_control_conf.set('libdir', get_option('prefix') / get_option('libdir'))
configure_file(
  input: 'data/fan-control/singularity-fan-control.service.in',
  output: 'singularity-fan-control.service',
  configuration: fan_control_conf,
  install_dir: get_option('prefix') / 'lib' / 'systemd' / 'system',
)
configure_file(
  input: 'data/fan-control/dev.sinty.FanControl.service.in',
  output: 'dev.sinty.FanControl.service',
  configuration: fan_control_conf,
  install_dir: get_option('datadir') / 'dbus-1' / 'system-services',
)
install_data('data/fan-control/dev.sinty.FanControl.conf',
  install_dir: get_option('datadir') / 'dbus-1' / 'system.d')
install_data('data/fan-control/dev.sinty.fan-control.policy',
  install_dir: get_option('datadir') / 'polkit-1' / 'actions')

if get_option('firewall-helper')
  executable('singularity-firewall-helper',
    sources: ['native/services/firewall-helper/main.c'],
    c_args: ['-DFIREWALL_STATE_FILE="@0@"'.format(get_option('firewall-state-file'))],
    install: true,
    install_dir: get_option('libexecdir'),
  )
  firewall_helper_conf = configuration_data()
  firewall_helper_conf.set('LIBEXECDIR', get_option('prefix') / get_option('libexecdir'))
  configure_file(
    input: 'data/firewall/dev.sinty.firewall.policy.in',
    output: 'dev.sinty.firewall.policy',
    configuration: firewall_helper_conf,
    install_dir: get_option('datadir') / 'polkit-1' / 'actions',
  )
endif

parental_helper_dir = get_option('prefix') / get_option('localstatedir') / 'lib' / 'singularity' / 'parental'
parental_helper = executable('singularity-parental-helper',
  sources: ['native/services/parental-helper/main.c'],
  c_args: ['-DSINGULARITY_PARENTAL_DIR="@0@"'.format(parental_helper_dir)],
  dependencies: [dependency('glib-2.0')],
  install: true,
  install_dir: get_option('libexecdir'),
)
parental_policy_conf = configuration_data()
parental_policy_conf.set('LIBEXECDIR', get_option('prefix') / get_option('libexecdir'))
configure_file(
  input: 'data/parental/dev.sinty.parental.policy.in',
  output: 'dev.sinty.parental.policy',
  configuration: parental_policy_conf,
  install_dir: get_option('datadir') / 'polkit-1' / 'actions',
)
install_data('data/parental/parental-controls.conf',
  install_dir: get_option('sysconfdir') / 'xdg' / 'singularity')
test('parental-helper', find_program('native/tests/parental_helper_test.sh'),
  args: [parental_helper.full_path()],
  depends: parental_helper,
  env: ['TMPDIR=' + meson.current_build_dir()])

if get_option('power-helper')
  executable('singularity-power-helper',
    sources: ['native/services/power-helper/main.c'],
    install: true,
    install_dir: get_option('libexecdir'),
  )
  power_helper_conf = configuration_data()
  power_helper_conf.set('LIBEXECDIR', get_option('prefix') / get_option('libexecdir'))
  configure_file(
    input: 'data/power/dev.sinty.power.policy.in',
    output: 'dev.sinty.power.policy',
    configuration: power_helper_conf,
    install_dir: get_option('datadir') / 'polkit-1' / 'actions',
  )
endif

install_data('data/icons/singularity-account-secure-mail.svg', 'data/icons/singularity-cpak.svg',
  install_dir: get_option('datadir') / 'icons' / 'hicolor' / 'scalable' / 'apps'
)

iride = find_program('iride', required: get_option('iride'))
if iride.found()
  custom_target('iride-icon',
    input: 'data/icons/iride/iride.json',
    output: 'singularity-account-secure-mail.iride',
    depend_files: files(
      'data/icons/iride/layers/000.svg',
      'data/icons/iride/layers/001.svg',
      'data/icons/iride/layers/002.svg',
      'data/icons/iride/layers/003.svg',
      'data/icons/iride/layers/004.svg',
      'data/icons/iride/layers/005.svg',
      'data/icons/iride/layers/006.svg',
      'data/icons/iride/layers/007.svg',
      'data/icons/iride/layers/008.svg',
      'data/icons/iride/layers/009.svg',
      'data/icons/iride/layers/010.svg',
      'data/icons/iride/layers/011.svg',
      'data/icons/iride/layers/012.svg',
      'data/icons/iride/layers/013.svg',
    ),
    command: [iride, 'build', meson.current_source_dir() / 'data' / 'icons' / 'iride', '@OUTPUT@'],
    install: true,
    install_dir: get_option('datadir') / 'icons' / 'hicolor' / 'scalable' / 'apps'
  )
endif

install_data(
  'data/icons/symbolic/sinty-ai-plan-symbolic.svg',
  'data/icons/symbolic/sinty-ai-ask-symbolic.svg',
  'data/icons/symbolic/sinty-ai-automatic-symbolic.svg',
  'data/icons/symbolic/sinty-ai-autopilot-symbolic.svg',
  'data/icons/symbolic/sinty-ai-computer-symbolic.svg',
  'data/icons/symbolic/sinty-ai-claude-symbolic.svg',
  'data/icons/symbolic/sinty-ai-anthropic-symbolic.svg',
  'data/icons/symbolic/sinty-ai-openai-symbolic.svg',
  'data/icons/symbolic/sinty-ai-ollama-symbolic.svg',
  install_dir: get_option('datadir') / 'icons' / 'hicolor' / 'symbolic' / 'apps'
)

install_data('data/notifications/dev.sinty.desktop.notifications.gschema.xml',
  install_dir: get_option('datadir') / 'glib-2.0' / 'schemas')

install_data('data/pulse/dev.sinty.desktop.pulse.gschema.xml',
  install_dir: get_option('datadir') / 'glib-2.0' / 'schemas')

crash_spool_dir = get_option('crash-spool-dir')
crash_conf = configuration_data()
crash_conf.set('SPOOL_DIR', crash_spool_dir)
crash_conf.set('LIBEXECDIR', get_option('prefix') / get_option('libexecdir'))
configure_file(
  input: 'data/crash/crash-reporter.conf.in',
  output: 'crash-reporter.conf',
  configuration: crash_conf,
  install_dir: get_option('sysconfdir') / 'xdg' / 'singularity',
)
install_data('data/crash/dev.sinty.desktop.crash.gschema.xml',
  install_dir: get_option('datadir') / 'glib-2.0' / 'schemas')
if get_option('crash-handler')
  crash_handler = executable('singularity-crash-handler',
    sources: ['native/services/crash-handler/main.c'],
    c_args: [
      '-DSINGULARITY_CRASH_CONFIG_FILE="@0@"'.format(get_option('prefix') / get_option('sysconfdir') / 'xdg' / 'singularity' / 'crash-reporter.conf'),
      '-DSINGULARITY_CRASH_SPOOL_DIR="@0@"'.format(crash_spool_dir),
    ],
    install: true,
    install_dir: get_option('libexecdir'),
  )
  configure_file(
    input: 'data/crash/50-singularity-crash-handler.conf.in',
    output: '50-singularity-crash-handler.conf.example',
    configuration: crash_conf,
    install_dir: get_option('datadir') / 'singularity' / 'crash',
  )
  test('crash-handler', find_program('native/tests/crash_handler_test.sh'),
    args: [crash_handler.full_path()],
    depends: crash_handler,
    env: ['TMPDIR=' + meson.current_build_dir()])
endif
