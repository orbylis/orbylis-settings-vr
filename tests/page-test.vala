/*
 * Copyright 2026 Orbylis Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// The VR Headset page, each test with a plug, window and fake server of its own. It needs a display.
// With SHOTS=<dir> it also saves pictures of the page.

namespace Vr.Tests {
    private TestDBus bus;

    public class PageTest : TestCase {
        private Fakes fakes;
        private Switchboard.Plug plug;
        private Gtk.Window window;

        public PageTest () {
            add_test ("search", found_by_searching);
            add_test ("not-installed", offers_what_is_missing);
            add_test ("switch", switch_starts_and_stops_the_server);
            add_test ("switch-failed", switch_returns_when_the_unit_cannot_change);
            add_test ("starting", says_it_is_starting);
            add_test ("pairing", pairing_shows_the_pin);
            add_test ("options", switches_follow_and_write_the_configuration);
            add_test ("calibrate", calibrate_opens_the_tool_in_a_terminal);
            add_test ("connected", connected_headset_is_described);
            add_test ("paired", paired_headsets_can_be_renamed_and_forgotten);
            add_test ("errors", errors_are_shown);
        }

        public override void set_up () {
            forget_state ();
            fakes = new Fakes (bus.get_bus_address ());
        }

        // GLib also calls this when it frees a case, one that never ran included
        public override void tear_down () {
            if (fakes == null) {
                return;
            }
            if (window != null) {
                window.destroy ();
                window = null;
                plug = null;
            }
            fakes.stop ();
            fakes = null;
            settle (50);
        }

        private void open () {
            plug = new Vr.Plug ();
            window = new Gtk.Window () {
                default_width = 800,
                default_height = 760,
                child = plug.get_widget ()
            };
            window.present ();
        }

        /* Installed and switched on, waiting for a headset */
        private void open_on () {
            install (Vr.SERVER_APP);
            install (Vr.STEAM_APP);
            put (root + "/enabled", "");
            open ();
            wait_for (() => state ("Waiting for a headset"), "the server to be on");
        }

        private static void collect (Gtk.Widget widget, Type type, GenericArray<Gtk.Widget> into) {
            if (widget.get_type ().is_a (type)) {
                into.add (widget);
            }
            for (var child = widget.get_first_child (); child != null; child = child.get_next_sibling ()) {
                collect (child, type, into);
            }
        }

        private GenericArray<Gtk.Widget> all (Type type) {
            var found = new GenericArray<Gtk.Widget> ();
            collect (window, type, found);
            return found;
        }

        private bool shown (string text) {
            foreach (var label in all (typeof (Gtk.Label))) {
                if (((Gtk.Label) label).label == text && label.get_mapped ()) {
                    return true;
                }
            }
            return false;
        }

        private bool state (string text) {
            return ((Vr.Page) plug.get_widget ()).status == text;
        }

        private Gtk.Button? button (string label_or_tooltip) {
            foreach (var widget in all (typeof (Gtk.Button))) {
                var button = (Gtk.Button) widget;
                if (button.get_mapped () && (button.label == label_or_tooltip || button.tooltip_text == label_or_tooltip)) {
                    return button;
                }
            }
            return null;
        }

        /* The header's switch, then the two of the Devices section, in the page's order */
        private Gtk.Switch[] switches () {
            Gtk.Switch status = null, input = null, tracked = null;
            foreach (var widget in all (typeof (Gtk.Switch))) {
                if (widget.get_ancestor (typeof (Gtk.ListBoxRow)) == null) {
                    status = (Gtk.Switch) widget;
                } else if (input == null) {
                    input = (Gtk.Switch) widget;
                } else {
                    tracked = (Gtk.Switch) widget;
                }
            }
            assert_nonnull (status);
            assert_nonnull (tracked);
            return { status, input, tracked };
        }

        private void publish_configuration () {
            fakes.changed ("JsonConfiguration", fakes.server.json_configuration);
        }

        private void shoot (string name) {
            var directory = Environment.get_variable ("SHOTS");
            if (directory == null) {
                return;
            }
            settle (800);
            var snapshot = new Gtk.Snapshot ();
            new Gtk.WidgetPaintable (window).snapshot (snapshot, window.get_width (), window.get_height ());
            window.get_native ().get_renderer ().render_texture (snapshot.free_to_node (), null)
                .save_to_png (Path.build_filename (directory, name + ".png"));
        }

        private void found_by_searching () {
            var found = new Vr.Plug ();
            assert_cmpstr (found.code_name, CompareOperator.EQ, "org.orbylis.settings.vr");
            assert_true (found.supported_settings.has_key ("input/vr"));
            Gee.TreeMap<string, string>? results = null;
            found.search.begin ("quest", (o, r) => results = found.search.end (r));
            wait_for (() => results != null, "the search");
            assert_true (results.has_key ("VR Headset → Meta Quest"));
            assert_true (found.get_widget () == found.get_widget ());
        }

        private void offers_what_is_missing () {
            open ();
            wait_for (() => state ("Not installed"), "the missing server");
            assert_true (shown ("WiVRn"));
            assert_true (shown ("Steam"));
            assert_false (switches ()[0].sensitive);
            shoot ("not-installed");

            // Installed while the page is open
            install (Vr.SERVER_APP);
            install (Vr.STEAM_APP);
            wait_for (() => state ("Off"), "the page to see the apps");
            assert_false (shown ("WiVRn"));
            assert_false (shown ("Steam"));
        }

        private void switch_starts_and_stops_the_server () {
            install (Vr.SERVER_APP);
            install (Vr.STEAM_APP);
            open ();
            wait_for (() => state ("Off") && switches ()[0].sensitive, "the page");
            shoot ("off");

            switches ()[0].active = true;
            wait_for (() => state ("Waiting for a headset"), "the server to be on");
            wait_for (() => FileUtils.test (root + "/enabled", FileTest.EXISTS), "the unit");
            assert_true (shown ("No headsets are paired yet"));
            shoot ("waiting");

            wait_for (() => switches ()[0].sensitive, "the switch");
            switches ()[0].active = false;
            wait_for (() => state ("Off") && !FileUtils.test (root + "/enabled", FileTest.EXISTS), "the unit to stop");
            assert_false (shown ("No headsets are paired yet"));
        }

        private void switch_returns_when_the_unit_cannot_change () {
            install (Vr.SERVER_APP);
            put (root + "/broken", "");
            open ();
            wait_for (() => state ("Off") && switches ()[0].sensitive, "the page");
            switches ()[0].active = true;
            wait_for (() => shown ("Couldn’t change VR streaming. Try again."), "the error");
            assert_false (switches ()[0].active);
            assert_true (state ("Off"));
        }

        private void says_it_is_starting () {
            fakes.stop ();
            install (Vr.SERVER_APP);
            put (root + "/enabled", "");
            open ();
            wait_for (() => state ("Starting…"), "the unit without its server");
            assert_true (shown ("If this doesn’t finish, turn VR streaming off and on again."));
            assert_false (shown ("No headsets are paired yet"));
        }

        private void pairing_shows_the_pin () {
            open_on ();
            button ("Pair a Headset").clicked ();
            wait_for (() => fakes.server.called ("EnablePairing 300"), "the request");

            fakes.changed ("Pin", "123456");
            fakes.changed ("PairingEnabled", true);
            wait_for (() => shown ("PIN: 123456"), "the PIN");
            assert_null (button ("Pair a Headset"));
            shoot ("pairing");

            button ("Stop Pairing").clicked ();
            wait_for (() => fakes.server.called ("DisablePairing"), "the request");
            fakes.changed ("PairingEnabled", false);
            wait_for (() => !shown ("PIN: 123456"), "pairing to end");

            // Not during a session
            fakes.changed ("SessionRunning", true);
            wait_for (() => !button ("Pair a Headset").sensitive, "the session");
        }

        private void switches_follow_and_write_the_configuration () {
            fakes.server.json_configuration = "{\"bitrate\": 1, \"use-steamvr-lh\": true}";
            open_on ();
            wait_for (() => switches ()[2].active, "the server's setting");
            assert_false (switches ()[1].active);

            switches ()[1].active = true;
            wait_for (() => "\"hid-forwarding\":true" in fakes.server.json_configuration, "the setting");
            assert_true ("\"bitrate\":1" in fakes.server.json_configuration);
            publish_configuration ();
            settle (200);
            assert_true (switches ()[1].active);

            switches ()[2].active = false;
            wait_for (() => "\"use-steamvr-lh\":false" in fakes.server.json_configuration, "the setting");
        }

        private void calibrate_opens_the_tool_in_a_terminal () {
            // GLib looks for this first when a program needs a terminal
            program ("xdg-terminal-exec", "printf '%%s\\n' \"$*\" >%s/terminal\n".printf (root));
            open_on ();
            assert_null (button ("Calibrate…"));
            fakes.server.json_configuration = "{\"use-steamvr-lh\": true}";
            publish_configuration ();
            wait_for (() => button ("Calibrate…") != null, "the button");
            // Needs the headset and the devices tracking
            assert_false (button ("Calibrate…").sensitive);

            fakes.changed ("HeadsetConnected", true);
            wait_for (() => button ("Calibrate…").sensitive, "the headset");
            button ("Calibrate…").clicked ();
            wait_for (() => "tui" in read (root + "/terminal"), "the terminal");
            assert_cmpstr (read (root + "/terminal").strip (), CompareOperator.EQ,
                           "/usr/bin/flatpak run --env=XR_RUNTIME_JSON=/app/share/openxr/1/openxr_wivrn.json "
                           + "--command=motoc io.github.wivrn.wivrn tui");
        }

        private void connected_headset_is_described () {
            open_on ();
            fakes.changed ("HeadsetConnected", true);
            wait_for (() => state ("Connected") && shown ("Headset"), "an unnamed headset");

            fakes.changed ("SystemName", "Meta Quest 3S");
            fakes.changed ("BatteryLevel", 0.82);
            fakes.changed ("PreferredRefreshRate", 90.0);
            fakes.changed ("Bitrate", new Variant.uint32 (50000000));
            wait_for (() => shown ("Battery 82% · 90 Hz · 50 Mbit/s"), "the details");
            assert_true (shown ("Meta Quest 3S"));
            assert_false (button ("Pair a Headset").sensitive);
            shoot ("connected");

            fakes.changed ("BatteryCharging", true);
            wait_for (() => shown ("Battery 82%, charging · 90 Hz · 50 Mbit/s"), "charging");

            button ("Disconnect").clicked ();
            wait_for (() => fakes.server.called ("Disconnect"), "the request");
            fakes.changed ("HeadsetConnected", false);
            wait_for (() => shown ("No headset connected"), "the headset to leave");
            assert_null (button ("Disconnect"));
        }

        private void paired_headsets_can_be_renamed_and_forgotten () {
            fakes.server.known_keys = { { "Meta Quest 3S", "abc", 1798200000 }, { "Old one", "def", 0 } };
            open_on ();
            wait_for (() => shown ("Old one"), "the headsets");
            assert_true (shown ("Never connected"));
            assert_true (shown ("Last connected %s".printf (new DateTime.from_unix_local (1798200000).format ("%x"))));
            assert_false (shown ("No headsets are paired yet"));

            var menus = all (typeof (Gtk.MenuButton));
            Gtk.Entry? entry = null;
            foreach (var menu in menus) {
                var popover = ((Gtk.MenuButton) menu).popover;
                if (popover != null && popover.child is Gtk.Entry && ((Gtk.Entry) popover.child).text == "Old one") {
                    entry = (Gtk.Entry) popover.child;
                }
            }
            assert_nonnull (entry);
            // An empty name changes nothing
            entry.text = "   ";
            entry.activate ();
            entry.text = " Spare ";
            entry.activate ();
            wait_for (() => fakes.server.called ("RenameKey def Spare"), "the new name");
            assert_false (fakes.server.called ("RenameKey def "));

            button ("Forget").clicked ();
            wait_for (() => fakes.server.called ("RevokeKey abc"), "the headset to be forgotten");
        }

        private void errors_are_shown () {
            open_on ();
            fakes.emit (Vr.BUS_NAME, "ServerError", new Variant ("(ss)", "Encoder", "No NVENC"));
            wait_for (() => shown ("Encoder: No NVENC"), "the server's error");

            fakes.server.refusing = true;
            button ("Pair a Headset").clicked ();
            wait_for (() => shown ("EnablePairing: Refused"), "the refusal");
        }
    }

    public int main (string[] args) {
        sandbox ();

        // The plug's own icon, where an installed one would be found
        var icons = root + "/data/icons/hicolor/scalable/devices";
        DirUtils.create_with_parents (icons, 0755);
        try {
            var source = Environment.get_variable ("G_TEST_SRCDIR") ?? ".";
            File.new_for_path (Path.build_filename (source, "data", "icons", "vr.svg")).copy (
                File.new_for_path (icons + "/org.orbylis.settings.vr.svg"), FileCopyFlags.NONE
            );
        } catch (Error e) {
            debug ("No icon: %s", e.message);
        }

        var private_session = private_bus ();
        if (private_session == null || !Gtk.init_check ()) {
            return 77;
        }
        bus = private_session;
        Granite.init ();
        if (Environment.get_variable ("SHOTS") != null) {
            var settings = Gtk.Settings.get_default ();
            settings.gtk_interface_color_scheme = Environment.get_variable ("SHOT_DARK") != null
                ? Gtk.InterfaceColorScheme.DARK : Gtk.InterfaceColorScheme.LIGHT;
            settings.gtk_icon_theme_name = "elementary";
            settings.gtk_font_name = "Inter 9";
        }

        Test.init (ref args);
        Log.set_always_fatal (LogLevelFlags.LEVEL_ERROR | LogLevelFlags.LEVEL_CRITICAL);
        // The cases call back into this, so it lives as long as the run
        var page_test = new PageTest ();
        TestSuite.get_root ().add_suite (page_test.take_suite ());
        var status = Test.run ();
        bus.stop ();
        Process.exit (status);
    }
}
