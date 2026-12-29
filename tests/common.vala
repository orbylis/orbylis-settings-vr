/*
 * Copyright 2026 Orbylis Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

// What the test programs share: a private session bus, a fake WiVRn on it, a fake systemctl and a home of their own.

namespace Vr.Tests {
    public struct FakeKey {
        public string name;
        public string key;
        public int64 last_seen;
    }

    [DBus (name = "io.github.wivrn.Server")]
    public class FakeServer : Object {
        public bool headset_connected { get; set; }
        public bool session_running { get; set; }
        public bool pairing_enabled { get; set; }
        public string pin { owned get; set; default = ""; }
        public string system_name { owned get; set; default = ""; }
        public double battery_level { get; set; default = -1; }
        public bool battery_charging { get; set; }
        public double preferred_refresh_rate { get; set; }
        public uint32 bitrate { get; set; }
        public FakeKey[] known_keys { owned get; set; default = {}; }
        public string json_configuration { owned get; set; default = "{\"bitrate\": 1}"; }

        private StringBuilder calls = new StringBuilder ();
        // Set to have every method refuse
        [DBus (visible = false)]
        public bool refusing = false;

        [DBus (visible = false)]
        public bool called (string call) {
            lock (calls) {
                return (call + "\n") in calls.str;
            }
        }

        private void record (string call) throws Error {
            lock (calls) {
                calls.append (call).append_c ('\n');
            }
            if (refusing) {
                throw new IOError.FAILED ("Refused");
            }
        }

        public void disconnect () throws Error {
            record ("Disconnect");
        }

        public string enable_pairing (int timeout_secs) throws Error {
            record ("EnablePairing %d".printf (timeout_secs));
            return "123456";
        }

        public void disable_pairing () throws Error {
            record ("DisablePairing");
        }

        public void rename_key (string public_key, string name) throws Error {
            record ("RenameKey %s %s".printf (public_key, name));
        }

        public void revoke_key (string public_key) throws Error {
            record ("RevokeKey " + public_key);
        }
    }

    /* The fake server on a connection and thread of its own, so that it can answer a caller that blocks */
    public class Fakes : Object {
        public FakeServer server = new FakeServer ();
        private DBusConnection connection;
        private string address;
        private MainContext context = new MainContext ();
        private MainLoop loop;
        private Thread<void> thread;
        private AsyncQueue<bool> ready = new AsyncQueue<bool> ();

        public Fakes (string address) {
            this.address = address;
            loop = new MainLoop (context);
            thread = new Thread<void> ("fakes", serve);
            ready.pop ();
        }

        private void serve () {
            context.push_thread_default ();
            try {
                connection = new DBusConnection.for_address_sync (
                    address, DBusConnectionFlags.AUTHENTICATION_CLIENT | DBusConnectionFlags.MESSAGE_BUS_CONNECTION
                );
                connection.exit_on_close = false;
                connection.register_object (Vr.OBJECT_PATH, server);
                connection.call_sync (
                    "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus", "RequestName",
                    new Variant ("(su)", Vr.BUS_NAME, 0), null, DBusCallFlags.NONE, -1
                );
            } catch (Error e) {
                error (e.message);
            }
            ready.push (true);
            loop.run ();
            context.pop_thread_default ();
        }

        // Vala's exporter doesn't announce changes
        public void changed (string name, Variant value) {
            var values = new VariantBuilder (new VariantType ("a{sv}"));
            values.add ("{sv}", name, value);
            string[] invalidated = {};
            emit ("org.freedesktop.DBus.Properties", "PropertiesChanged",
                  new Variant ("(s@a{sv}^as)", Vr.BUS_NAME, values.end (), invalidated));
        }

        public void emit (string @interface, string name, Variant parameters) {
            try {
                connection.emit_signal (null, Vr.OBJECT_PATH, @interface, name, parameters);
            } catch (Error e) {
                error (e.message);
            }
        }

        /* Leaves the bus, as a server that stops does */
        public void stop () {
            if (thread == null) {
                return;
            }
            try {
                connection.close_sync ();
            } catch (Error e) {
                error (e.message);
            }
            var quit = new IdleSource ();
            quit.set_callback (() => {
                loop.quit ();
                return Source.REMOVE;
            });
            quit.attach (context);
            thread.join ();
            thread = null;
        }
    }

    public delegate bool Condition ();

    public void settle (uint ms = 100) {
        var loop = new MainLoop ();
        Timeout.add (ms, () => {
            loop.quit ();
            return Source.REMOVE;
        });
        loop.run ();
    }

    public void wait_for (Condition condition, string what) {
        var deadline = get_monotonic_time () + 10 * TimeSpan.SECOND;
        while (!condition ()) {
            if (get_monotonic_time () > deadline) {
                Test.message ("Timed out waiting for %s", what);
                assert_not_reached ();
            }
            settle (20);
        }
    }

    // The root of everything a test program writes; "bin" is first on PATH
    public string root;

    // Before anything asks GLib for a folder: it remembers the first answer
    public void sandbox () {
        try {
            root = DirUtils.make_tmp ("vr-test-XXXXXX");
        } catch (FileError e) {
            error (e.message);
        }
        Environment.set_variable ("XDG_DATA_HOME", root + "/data", true);
        Environment.set_variable ("FLATPAK_SYSTEM_DIR", root + "/system", true);
        Environment.set_variable ("PATH", root + "/bin:" + Environment.get_variable ("PATH"), true);
        // Records each call; "enabled" says whether the unit is, and "broken" makes changing it fail
        program ("systemctl", """echo "$*" >>%1$s/systemctl
case "$*" in
    *is-enabled*) test -e %1$s/enabled ;;
    *" enable "*) test ! -e %1$s/broken && touch %1$s/enabled ;;
    *) test ! -e %1$s/broken && rm -f %1$s/enabled ;;
esac
""".printf (root));
    }

    public void program (string name, string script) {
        put (root + "/bin/" + name, "#!/bin/sh\n" + script);
        FileUtils.chmod (root + "/bin/" + name, 0755);
    }

    public void put (string path, string contents) {
        DirUtils.create_with_parents (Path.get_dirname (path), 0755);
        try {
            FileUtils.set_contents (path, contents);
        } catch (FileError e) {
            error (e.message);
        }
    }

    public string read (string path) {
        try {
            string contents;
            FileUtils.get_contents (path, out contents);
            return contents;
        } catch (FileError e) {
            return "";
        }
    }

    public void install (string app_id) {
        DirUtils.create_with_parents (root + "/system/app/" + app_id, 0755);
    }

    /* What one test leaves behind that the next must not see */
    public void forget_state () {
        foreach (unowned var name in new string[] { "enabled", "broken", "systemctl", "terminal" }) {
            FileUtils.unlink (root + "/" + name);
        }
        foreach (unowned var app in new string[] { Vr.SERVER_APP, Vr.STEAM_APP }) {
            DirUtils.remove (root + "/system/app/" + app);
            DirUtils.remove (root + "/data/flatpak/app/" + app);
        }
    }

    /* A private bus, standing in for both the session and the system one, for the whole program: GLib keeps one session connection per process. Nothing without
     * dbus-daemon. */
    public TestDBus? private_bus () {
        if (Environment.find_program_in_path ("dbus-daemon") == null) {
            return null;
        }
        // Starting the bus unsets what GTK needs to reach the display server
        var display = Environment.get_variable ("DISPLAY");
        var runtime = Environment.get_variable ("XDG_RUNTIME_DIR");
        var bus = new TestDBus (TestDBusFlags.NONE);
        bus.up ();
        if (display != null) {
            Environment.set_variable ("DISPLAY", display, true);
        }
        if (runtime != null) {
            Environment.set_variable ("XDG_RUNTIME_DIR", runtime, true);
        }
        Environment.set_variable ("DBUS_SYSTEM_BUS_ADDRESS", bus.get_bus_address (), true);
        return bus;
    }
}
