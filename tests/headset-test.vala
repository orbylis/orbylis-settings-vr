/*
 * Copyright 2026 Orbylis Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// What the page talks to (Headset.vala): the server's interface, its user unit and which apps are installed.

namespace Vr.Tests {
    private const string DOMAIN = "org.orbylis.settings.vr";
    private TestDBus bus;

    public class ServerTest : TestCase {
        private Fakes fakes;
        private Server server;
        private int changes;
        private string[] failures;

        public ServerTest () {
            add_test ("reads-the-properties", reads_properties);
            add_test ("reads-the-paired-headsets", reads_paired_headsets);
            add_test ("reads-as-off-when-absent", reads_as_off_when_absent);
            add_test ("reads-the-options", reads_options);
            add_test ("keeps-the-rest-of-the-configuration", keeps_configuration);
            add_test ("replaces-an-unreadable-configuration", replaces_unreadable_configuration);
            add_test ("reports-a-refused-call", reports_refused_call);
            add_test ("passes-on-server-errors", passes_on_server_errors);
        }

        public override void set_up () {
            fakes = new Fakes (bus.get_bus_address ());
            server = new Server ();
            changes = 0;
            failures = {};
            server.changed.connect (() => changes++);
            server.failed.connect ((where, message) => failures += where + ": " + message);
        }

        // GLib also calls this when it frees a case, one that never ran included
        public override void tear_down () {
            if (fakes == null) {
                return;
            }
            server = null;
            fakes.stop ();
            fakes = null;
            settle (50);
        }

        private void connect_server () {
            server.connect_bus.begin ();
            wait_for (() => changes > 0, "the proxy");
            assert_true (server.running);
        }

        private void set_option (string key, bool on) {
            var done = false;
            server.set_option.begin (key, on, () => done = true);
            wait_for (() => done, "the setting");
        }

        private void reads_properties () {
            fakes.server.headset_connected = true;
            fakes.server.system_name = "Quest";
            fakes.server.battery_level = 0.5;
            fakes.server.bitrate = 50000000;
            connect_server ();
            assert_true (server.get_flag ("HeadsetConnected"));
            assert_false (server.get_flag ("SessionRunning"));
            // Not there, or of another type
            assert_false (server.get_flag ("Nothing"));
            assert_false (server.get_flag ("SystemName"));
            assert_cmpstr (server.get_text ("SystemName"), CompareOperator.EQ, "Quest");
            assert_cmpstr (server.get_text ("BatteryLevel"), CompareOperator.EQ, "");
            assert_cmpfloat (server.get_number ("BatteryLevel", -1), CompareOperator.EQ, 0.5);
            assert_cmpfloat (server.get_number ("Bitrate", 0), CompareOperator.EQ, 50000000);
            assert_cmpfloat (server.get_number ("SystemName", 7), CompareOperator.EQ, 7);
            assert_cmpfloat (server.get_number ("Nothing", 7), CompareOperator.EQ, 7);
        }

        private void reads_paired_headsets () {
            fakes.server.known_keys = { { "One", "a", 1798200000 }, { "Two", "b", 0 } };
            connect_server ();
            var headsets = server.paired ();
            assert_cmpint (headsets.length, CompareOperator.EQ, 2);
            assert_cmpstr (headsets[0].name, CompareOperator.EQ, "One");
            assert_cmpstr (headsets[0].key, CompareOperator.EQ, "a");
            assert_true (headsets[0].last_seen == 1798200000);
            assert_true (headsets[1].last_seen == 0);
        }

        private void reads_as_off_when_absent () {
            fakes.stop ();
            server.connect_bus.begin ();
            wait_for (() => changes > 0, "the proxy");
            assert_false (server.running);
            assert_false (server.get_flag ("HeadsetConnected"));
            assert_cmpint (server.paired ().length, CompareOperator.EQ, 0);
            // Nothing to ask, and nothing to report
            set_option ("hid-forwarding", true);
            var done = false;
            server.call.begin ("Disconnect", null, () => done = true);
            wait_for (() => done, "the call");
            assert_cmpint (failures.length, CompareOperator.EQ, 0);
        }

        private void reads_options () {
            fakes.server.json_configuration = "{\"on\": true, \"off\": false, \"text\": \"true\"}";
            connect_server ();
            assert_true (server.get_option ("on"));
            assert_false (server.get_option ("off"));
            assert_false (server.get_option ("text"));
            assert_false (server.get_option ("missing"));
        }

        private void keeps_configuration () {
            fakes.server.json_configuration = "{\"bitrate\": 1, \"encoder\": {\"name\": \"nvenc\"}}";
            connect_server ();
            set_option ("hid-forwarding", true);
            var written = fakes.server.json_configuration;
            assert_true ("\"hid-forwarding\":true" in written);
            assert_true ("\"bitrate\":1" in written);
            assert_true ("\"name\":\"nvenc\"" in written);
        }

        private void replaces_unreadable_configuration () {
            fakes.server.json_configuration = "{not json";
            connect_server ();
            Test.expect_message (DOMAIN, LogLevelFlags.LEVEL_WARNING, "*Unreadable server configuration*");
            set_option ("use-steamvr-lh", true);
            Test.assert_expected_messages ();
            assert_cmpstr (fakes.server.json_configuration, CompareOperator.EQ, "{\"use-steamvr-lh\":true}");
        }

        private void reports_refused_call () {
            fakes.server.refusing = true;
            connect_server ();
            var done = false;
            server.call.begin ("RevokeKey", new Variant ("(s)", "abc"), () => done = true);
            wait_for (() => done, "the call");
            assert_true (fakes.server.called ("RevokeKey abc"));
            assert_cmpstr (string.joinv (",", failures), CompareOperator.EQ, "RevokeKey: Refused");
        }

        private void passes_on_server_errors () {
            connect_server ();
            fakes.emit (Vr.BUS_NAME, "ServerError", new Variant ("(ss)", "Encoder", "No NVENC"));
            wait_for (() => failures.length == 1, "the error");
            assert_cmpstr (failures[0], CompareOperator.EQ, "Encoder: No NVENC");

            var before = changes;
            fakes.stop ();
            wait_for (() => changes > before && !server.running, "the server to leave");
        }
    }

    public class ServiceTest : TestCase {
        private Service service = new Service ();

        public ServiceTest () {
            add_test ("turns-the-unit-on-and-off", turns_the_unit_on_and_off);
            add_test ("says-when-it-could-not", says_when_it_could_not);
            add_test ("without-systemctl", without_systemctl);
            add_test ("finds-installed-apps", finds_installed_apps);
        }

        public override void set_up () {
            forget_state ();
        }

        private bool run (bool? set = null) {
            bool? result = null;
            if (set == null) {
                service.enabled.begin ((o, r) => result = service.enabled.end (r));
            } else {
                service.set_enabled.begin (set, (o, r) => result = service.set_enabled.end (r));
            }
            wait_for (() => result != null, "systemctl");
            return result;
        }

        private void turns_the_unit_on_and_off () {
            assert_false (run ());
            assert_true (run (true));
            assert_true (run ());
            assert_true (run (false));
            assert_false (run ());
            var calls = read (root + "/systemctl");
            assert_true ("--user enable --now orbylis-vr-server.service\n" in calls);
            assert_true ("--user disable --now orbylis-vr-server.service\n" in calls);
        }

        private void says_when_it_could_not () {
            put (root + "/broken", "");
            assert_false (run (true));
        }

        private void without_systemctl () {
            if (Test.subprocess ()) {
                Environment.set_variable ("PATH", "/nonexistent", true);
                Test.expect_message (DOMAIN, LogLevelFlags.LEVEL_WARNING, "*Could not run systemctl*");
                assert_false (run ());
                Test.assert_expected_messages ();
                return;
            }
            Test.trap_subprocess (null, 0, 0);
            Test.trap_assert_passed ();
        }

        private void finds_installed_apps () {
            assert_false (app_installed (Vr.SERVER_APP));
            install (Vr.SERVER_APP);
            assert_true (app_installed (Vr.SERVER_APP));
            assert_false (app_installed (Vr.STEAM_APP));
            // Installed for this person alone
            DirUtils.create_with_parents (root + "/data/flatpak/app/" + Vr.STEAM_APP, 0755);
            assert_true (app_installed (Vr.STEAM_APP));
        }
    }

    public int main (string[] args) {
        sandbox ();
        var private_session = private_bus ();
        if (private_session == null) {
            return 77;
        }
        bus = private_session;
        Test.init (ref args);
        // The cases call back into these, so they live as long as the run
        var server_test = new ServerTest ();
        var service_test = new ServiceTest ();
        TestSuite.get_root ().add_suite (server_test.take_suite ());
        TestSuite.get_root ().add_suite (service_test.take_suite ());
        var status = Test.run ();
        // Leaving without waiting for the session connection, which the library keeps
        bus.stop ();
        Process.exit (status);
    }
}
