/*
 * Copyright 2026 Orbylis Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

public class Vr.Page : Switchboard.SettingsPage {
    // How long a new headset has to be given the PIN
    private const int PAIRING_SECONDS = 300;

    private Server server = new Server ();
    private Service service = new Service ();
    private bool wanted = false;
    private bool switching = false;

    private Gtk.ListBox setup_list;
    private Gtk.ListBoxRow server_row;
    private Gtk.ListBoxRow steam_row;
    private Gtk.Box headset_section;
    private Gtk.Box pairing_section;
    private Gtk.Label headset_title;
    private Gtk.Label headset_detail;
    private Gtk.Button disconnect_button;
    private Gtk.ListBox paired_list;
    private Gtk.Label paired_placeholder;
    private Gtk.Button pair_button;
    private Gtk.Label pin_label;
    private Gtk.Button cancel_button;
    private Gtk.Box pin_box;
    private Gtk.Label error_label;
    private Gtk.Box devices_section;
    private Gtk.Switch input_switch;
    private Gtk.Switch tracked_switch;
    private Gtk.Button calibrate_button;
    private string paired_shown = "";
    private uint poll_id = 0;

    public Page () {
        Object (
            title: _("VR Headset"),
            icon: new ThemedIcon ("org.orbylis.settings.vr"),
            activatable: true,
            show_end_title_buttons: true,
            description: _("Play PC VR games on a Meta Quest or other standalone headset, over Wi-Fi or a USB cable.")
        );
    }

    construct {
        error_label = new Gtk.Label ("") {
            visible = false,
            wrap = true,
            xalign = 0
        };
        error_label.add_css_class (Granite.CssClass.ERROR);

        setup_list = card_list ();
        server_row = install_row (
            _("WiVRn"), _("Streams games from this computer to the headset"), SERVER_APP
        );
        steam_row = install_row (_("Steam"), _("Where most VR games come from"), STEAM_APP);
        setup_list.append (server_row);
        setup_list.append (steam_row);

        headset_title = new Gtk.Label ("") { halign = START, wrap = true, xalign = 0 };
        headset_detail = new Gtk.Label ("") { halign = START, wrap = true, xalign = 0 };
        headset_detail.add_css_class (Granite.CssClass.DIM);
        var headset_labels = new Gtk.Box (VERTICAL, 3) { hexpand = true };
        headset_labels.append (headset_title);
        headset_labels.append (headset_detail);
        disconnect_button = new Gtk.Button.with_label (_("Disconnect")) { valign = CENTER };
        disconnect_button.clicked.connect (() => server.call.begin ("Disconnect"));
        var headset_row = new Gtk.Box (HORIZONTAL, 12);
        headset_row.append (headset_labels);
        headset_row.append (disconnect_button);
        var headset_list = card_list ();
        headset_list.append (new Gtk.ListBoxRow () { activatable = false, child = headset_row });
        headset_section = section (_("Headset"), headset_list);

        paired_list = card_list ();
        paired_placeholder = new Gtk.Label (_("No headsets are paired yet")) {
            margin_top = 12,
            margin_bottom = 12
        };
        paired_placeholder.add_css_class (Granite.CssClass.DIM);
        paired_list.set_placeholder (paired_placeholder);

        var app_hint = new Gtk.Label (
            _("On the headset, install WiVRn from the Meta Store, open it and choose this computer. The headset app and this computer must be the same version: update both if the headset says they differ.")
        ) { wrap = true, xalign = 0 };
        app_hint.add_css_class (Granite.CssClass.DIM);

        pair_button = new Gtk.Button.with_label (_("Pair a Headset")) { halign = START };
        pair_button.clicked.connect (() => server.call.begin ("EnablePairing", new Variant ("(i)", PAIRING_SECONDS)));

        pin_label = new Gtk.Label ("") { selectable = true, hexpand = true, xalign = 0 };
        pin_label.add_css_class (Granite.STYLE_CLASS_H2_LABEL);
        cancel_button = new Gtk.Button.with_label (_("Stop Pairing")) { valign = CENTER };
        cancel_button.clicked.connect (() => server.call.begin ("DisablePairing"));
        pin_box = new Gtk.Box (HORIZONTAL, 12);
        pin_box.append (pin_label);
        pin_box.append (cancel_button);

        pairing_section = section (_("Paired Headsets"), paired_list);
        pairing_section.append (pin_box);
        pairing_section.append (pair_button);
        pairing_section.append (app_hint);

        input_switch = new Gtk.Switch () { valign = CENTER };
        tracked_switch = new Gtk.Switch () { valign = CENTER };
        input_switch.notify["active"].connect (() => option_changed ("hid-forwarding", input_switch));
        tracked_switch.notify["active"].connect (() => option_changed ("use-steamvr-lh", tracked_switch));
        calibrate_button = new Gtk.Button.with_label (_("Calibrate…")) { valign = CENTER };
        calibrate_button.clicked.connect (calibrate);

        var devices_list = card_list ();
        devices_list.append (option_row (
            _("Keyboard, mouse and game controller"),
            _("Let the headset’s own type and point on this computer. Also turn this on in the headset."),
            input_switch
        ));
        devices_list.append (option_row (
            _("SteamVR controllers and trackers"),
            _("Use base station devices with the headset. Needs SteamVR installed. Plug their dongles in before the headset connects."),
            tracked_switch, calibrate_button
        ));
        devices_section = section (_("Devices"), devices_list);

        var box = new Gtk.Box (VERTICAL, 24);
        box.append (error_label);
        box.append (section (_("Set Up"), setup_list));
        box.append (headset_section);
        box.append (pairing_section);
        box.append (devices_section);
        child = box;

        status_switch.notify["active"].connect (switch_changed);
        server.changed.connect (refresh);
        server.failed.connect ((where, message) => {
            error_label.label = "%s: %s".printf (where, message);
            error_label.visible = true;
        });

        // Apps may be installed, or the unit changed, while the page is open
        map.connect (() => {
            reload.begin ();
            if (poll_id == 0) {
                poll_id = Timeout.add_seconds (3, () => {
                    reload.begin ();
                    return Source.CONTINUE;
                });
            }
        });
        unmap.connect (() => {
            if (poll_id != 0) {
                Source.remove (poll_id);
                poll_id = 0;
            }
        });

        refresh ();
        server.connect_bus.begin ();
    }

    private static Gtk.ListBox card_list () {
        var list = new Gtk.ListBox () {
            overflow = HIDDEN,
            selection_mode = NONE
        };
        list.add_css_class (Granite.STYLE_CLASS_RICH_LIST);
        list.add_css_class (Granite.STYLE_CLASS_CARD);
        list.add_css_class (Granite.STYLE_CLASS_ROUNDED);
        return list;
    }

    private static Gtk.Box section (string heading, Gtk.Widget content) {
        var box = new Gtk.Box (VERTICAL, 12);
        box.append (new Granite.HeaderLabel (heading));
        box.append (content);
        return box;
    }

    private Gtk.ListBoxRow install_row (string name, string purpose, string app_id) {
        var name_label = new Gtk.Label (name) { halign = START };
        var purpose_label = new Gtk.Label (purpose) { halign = START, wrap = true, xalign = 0 };
        purpose_label.add_css_class (Granite.CssClass.DIM);
        var labels = new Gtk.Box (VERTICAL, 3) { hexpand = true };
        labels.append (name_label);
        labels.append (purpose_label);
        var button = new Gtk.Button.with_label (_("Install…")) { valign = CENTER };
        button.clicked.connect (() => {
            new Gtk.UriLauncher ("appstream://" + app_id).launch.begin ((Gtk.Window) get_root (), null);
        });
        var box = new Gtk.Box (HORIZONTAL, 12);
        box.append (labels);
        box.append (button);
        return new Gtk.ListBoxRow () { activatable = false, child = box };
    }

    private static Gtk.ListBoxRow option_row (
        string name, string purpose, Gtk.Switch toggle, Gtk.Button? button = null
    ) {
        var name_label = new Gtk.Label (name) { halign = START, wrap = true, xalign = 0 };
        var purpose_label = new Gtk.Label (purpose) { halign = START, wrap = true, xalign = 0 };
        purpose_label.add_css_class (Granite.CssClass.DIM);
        var labels = new Gtk.Box (VERTICAL, 3) { hexpand = true };
        labels.append (name_label);
        labels.append (purpose_label);
        var box = new Gtk.Box (HORIZONTAL, 12);
        box.append (labels);
        if (button != null) {
            box.append (button);
        }
        box.append (toggle);
        toggle.update_property (Gtk.AccessibleProperty.LABEL, name, -1);
        return new Gtk.ListBoxRow () { activatable = false, child = box };
    }

    private void option_changed (string key, Gtk.Switch toggle) {
        // Also reached when refresh () shows what the server already has
        if (toggle.active != server.get_option (key)) {
            server.set_option.begin (key, toggle.active);
        }
    }

    /* The calibration tool asks which devices to line up, in a terminal */
    private void calibrate () {
        try {
            AppInfo.create_from_commandline (
                "/usr/bin/flatpak run --env=XR_RUNTIME_JSON=/app/share/openxr/1/openxr_wivrn.json --command=motoc "
                    + SERVER_APP + " tui", _("Calibrate Tracked Devices"),
                AppInfoCreateFlags.NEEDS_TERMINAL
            ).launch (null, null);
        } catch (Error e) {
            error_label.label = _("Couldn’t open the calibration tool: %s").printf (e.message);
            error_label.visible = true;
        }
    }

    private async void reload () {
        if (!switching) {
            var on = yield service.enabled ();
            if (!switching && on != wanted) {
                wanted = on;
                status_switch.active = on;
            }
        }
        refresh ();
    }

    private void switch_changed () {
        if (status_switch.active != wanted) {
            apply_switch.begin ();
        }
    }

    private async void apply_switch () {
        switching = true;
        status_switch.sensitive = false;
        wanted = status_switch.active;
        error_label.visible = false;
        refresh ();
        if (!yield service.set_enabled (wanted)) {
            wanted = yield service.enabled ();
            status_switch.active = wanted;
            error_label.label = _("Couldn’t change VR streaming. Try again.");
            error_label.visible = true;
        }
        switching = false;
        refresh ();
    }

    private void refresh () {
        var installed = app_installed (SERVER_APP);
        var steam = app_installed (STEAM_APP);
        server_row.visible = !installed;
        steam_row.visible = !steam;
        setup_list.get_parent ().visible = !installed || !steam;
        status_switch.sensitive = installed && !switching;

        var on = installed && wanted;
        var connected = server.get_flag ("HeadsetConnected");
        headset_section.visible = on;
        pairing_section.visible = on && server.running;
        devices_section.visible = on && server.running;
        input_switch.active = server.get_option ("hid-forwarding");
        tracked_switch.active = server.get_option ("use-steamvr-lh");
        // It needs the headset and the devices both tracking
        calibrate_button.visible = tracked_switch.active;
        calibrate_button.sensitive = connected;

        if (!installed) {
            set_state (_("Not installed"), StatusType.OFFLINE);
        } else if (!wanted) {
            set_state (_("Off"), StatusType.OFFLINE);
        } else if (!server.running) {
            set_state (_("Starting…"), StatusType.WARNING);
        } else if (connected) {
            set_state (_("Connected"), StatusType.SUCCESS);
        } else {
            set_state (_("Waiting for a headset"), StatusType.SUCCESS);
        }

        refresh_headset (connected);
        refresh_pairing (connected);
        refresh_paired ();
    }

    private void set_state (string text, StatusType type) {
        status = text;
        status_type = type;
    }

    private void refresh_headset (bool connected) {
        disconnect_button.visible = connected;
        if (!server.running) {
            headset_title.label = _("Starting…");
            headset_detail.label = _("If this doesn’t finish, turn VR streaming off and on again.");
            return;
        }
        if (!connected) {
            headset_title.label = _("No headset connected");
            headset_detail.label = _("Open WiVRn on the headset, on the same network as this computer or connected by USB.");
            return;
        }

        var name = server.get_text ("SystemName");
        headset_title.label = name != "" ? name : _("Headset");

        string[] details = {};
        var battery = server.get_number ("BatteryLevel", -1);
        if (battery >= 0) {
            var percent = (int) Math.round (battery * 100);
            details += server.get_flag ("BatteryCharging")
                ? _("Battery %d%%, charging").printf (percent)
                : _("Battery %d%%").printf (percent);
        }
        var rate = server.get_number ("PreferredRefreshRate", 0);
        if (rate > 0) {
            details += _("%.0f Hz").printf (rate);
        }
        var bitrate = server.get_number ("Bitrate", 0);
        if (bitrate > 0) {
            details += _("%.0f Mbit/s").printf (bitrate / 1000000);
        }
        headset_detail.label = string.joinv (" · ", details);
    }

    private void refresh_pairing (bool connected) {
        var pairing = server.get_flag ("PairingEnabled");
        pin_box.visible = pairing;
        pin_label.label = _("PIN: %s").printf (server.get_text ("Pin"));
        // The server refuses to pair during a session
        pair_button.visible = !pairing;
        pair_button.sensitive = !connected && !server.get_flag ("SessionRunning");
    }

    private void refresh_paired () {
        var headsets = server.paired ();
        var listing = new StringBuilder ();
        foreach (var headset in headsets) {
            listing.append_printf ("%s\n%s\n%s\n", headset.key, headset.name, headset.last_seen.to_string ());
        }
        // Rebuilding would close an open rename box
        if (listing.str == paired_shown) {
            return;
        }
        paired_shown = listing.str;

        for (var row = paired_list.get_row_at_index (0); row != null; row = paired_list.get_row_at_index (0)) {
            paired_list.remove (row);
        }
        foreach (var headset in headsets) {
            paired_list.append (paired_row (headset));
        }
    }

    private Gtk.ListBoxRow paired_row (PairedHeadset headset) {
        var name = new Gtk.Label (headset.name) { halign = START, ellipsize = END };
        var seen = new Gtk.Label (
            headset.last_seen > 0
                ? _("Last connected %s").printf (new DateTime.from_unix_local (headset.last_seen).format ("%x"))
                : _("Never connected")
        ) { halign = START };
        seen.add_css_class (Granite.CssClass.DIM);
        var labels = new Gtk.Box (VERTICAL, 3) { hexpand = true };
        labels.append (name);
        labels.append (seen);

        var entry = new Gtk.Entry () { text = headset.name };
        var popover = new Gtk.Popover () { child = entry };
        var rename = new Gtk.MenuButton () {
            icon_name = "document-edit-symbolic",
            popover = popover,
            tooltip_text = _("Rename"),
            valign = CENTER
        };
        entry.activate.connect (() => {
            var text = entry.text.strip ();
            popover.popdown ();
            if (text != "") {
                server.call.begin ("RenameKey", new Variant ("(ss)", headset.key, text));
            }
        });

        var forget = new Gtk.Button.from_icon_name ("edit-delete-symbolic") {
            tooltip_text = _("Forget"),
            valign = CENTER
        };
        forget.clicked.connect (() => server.call.begin ("RevokeKey", new Variant ("(s)", headset.key)));

        var box = new Gtk.Box (HORIZONTAL, 12);
        box.append (labels);
        box.append (rename);
        box.append (forget);
        return new Gtk.ListBoxRow () { activatable = false, child = box };
    }
}
