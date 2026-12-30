# VR Headset Settings

Settings panel (Hardware) that sets up streaming PC VR games to a standalone headset (Meta Quest): it turns the WiVRn
server on and off, pairs headsets and shows the connected one. WiVRn itself is a Flatpak from the Orbylis remote; this
panel is its interface, over D-Bus. See `docs/adr/0046-vr-headsets.md` in the Orbylis documentation.

## Building and Installation

You'll need the following dependencies:

* liborbylissettings-dev
* libgranite-7-dev
* libgee-0.8-dev
* meson
* valac

    meson setup build --prefix=/usr
    ninja -C build
