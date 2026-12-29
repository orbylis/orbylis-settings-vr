/*
 * Copyright 2026 Orbylis Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

public class Vr.Plug : Switchboard.Plug {
    private Page page;

    public Plug () {
        GLib.Intl.bindtextdomain (GETTEXT_PACKAGE, LOCALEDIR);
        GLib.Intl.bind_textdomain_codeset (GETTEXT_PACKAGE, "UTF-8");

        var settings = new Gee.TreeMap<string, string?> (null, null);
        settings.set ("input/vr", null);

        Object (
            category: Category.HARDWARE,
            code_name: "org.orbylis.settings.vr",
            display_name: _("VR Headset"),
            description: _("Play PC VR games on a headset"),
            icon: "org.orbylis.settings.vr",
            supported_settings: settings
        );
    }

    public override Gtk.Widget get_widget () {
        if (page == null) {
            page = new Page ();
        }

        return page;
    }

    public override void shown () {
    }

    public override void hidden () {
    }

    public override void search_callback (string location) {
    }

    public override async Gee.TreeMap<string, string> search (string search) {
        var search_results = new Gee.TreeMap<string, string> (
            (GLib.CompareDataFunc<string>)strcmp,
            (Gee.EqualDataFunc<string>)str_equal
        );
        search_results.set ("%s → %s".printf (display_name, _("Pair a headset")), "");
        search_results.set ("%s → %s".printf (display_name, _("Meta Quest")), "");

        return search_results;
    }
}

public Switchboard.Plug get_plug (Module module) {
    debug ("Activating VR Headset plug");

    return new Vr.Plug ();
}
