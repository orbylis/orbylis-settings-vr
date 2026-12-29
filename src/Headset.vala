/*
 * Copyright 2026 Orbylis Desktop Project
 * SPDX-License-Identifier: GPL-3.0-or-later
 */

/* What the page talks to: WiVRn's D-Bus interface on the session bus, the user unit that runs the server, and which
 * apps are installed. docs/adr/0046 in the Orbylis documentation. */
namespace Vr {
    public const string SERVER_APP = "io.github.wivrn.wivrn";
    public const string STEAM_APP = "com.valvesoftware.Steam";
    public const string BUS_NAME = "io.github.wivrn.Server";
    public const string OBJECT_PATH = "/io/github/wivrn/Server";
    public const string UNIT = "orbylis-vr-server.service";

    public class PairedHeadset : Object {
        public string name { get; construct; }
        public string key { get; construct; }
        /* Seconds since 1970, or 0 when it never connected */
        public int64 last_seen { get; construct; }

        public PairedHeadset (string name, string key, int64 last_seen) {
            Object (name: name, key: key, last_seen: last_seen);
        }
    }

    /** The running server. Everything reads as off while it isn't on the bus. */
    public class Server : Object {
        public signal void changed ();
        public signal void failed (string where, string message);

        private DBusProxy? proxy = null;

        public bool running { get { return proxy != null && proxy.g_name_owner != null; } }

        public async void connect_bus () {
            try {
                proxy = yield new DBusProxy.for_bus (
                    BusType.SESSION, DBusProxyFlags.DO_NOT_AUTO_START, null, BUS_NAME, OBJECT_PATH, BUS_NAME
                );
            } catch (Error e) {
                warning ("Could not reach the session bus: %s", e.message);
                return;
            }

            proxy.g_properties_changed.connect (() => changed ());
            proxy.notify["g-name-owner"].connect (() => changed ());
            proxy.g_signal.connect ((sender, signal_name, parameters) => {
                if (signal_name == "ServerError") {
                    string where, message;
                    parameters.get ("(ss)", out where, out message);
                    failed (where, message);
                }
            });
            changed ();
        }

        private Variant? property (string name) {
            return running ? proxy.get_cached_property (name) : null;
        }

        public bool get_flag (string name) {
            var value = property (name);
            return value != null && value.is_of_type (VariantType.BOOLEAN) && value.get_boolean ();
        }

        public string get_text (string name) {
            var value = property (name);
            return value != null && value.is_of_type (VariantType.STRING) ? value.get_string () : "";
        }

        public double get_number (string name, double fallback) {
            var value = property (name);
            if (value == null) {
                return fallback;
            }

            if (value.is_of_type (VariantType.DOUBLE)) {
                return value.get_double ();
            }

            return value.is_of_type (VariantType.UINT32) ? value.get_uint32 () : fallback;
        }

        public PairedHeadset[] paired () {
            PairedHeadset[] headsets = {};
            var value = property ("KnownKeys");
            if (value == null || !value.is_of_type (new VariantType ("a(ssx)"))) {
                return headsets;
            }

            var iter = value.iterator ();
            string name, key;
            int64 last_seen;
            while (iter.next ("(ssx)", out name, out key, out last_seen)) {
                headsets += new PairedHeadset (name, key, last_seen);
            }

            return headsets;
        }

        /* The server's settings file, as JSON. It reads them when a headset connects. */
        private Json.Object configuration () {
            var text = get_text ("JsonConfiguration");
            try {
                var node = text != "" ? Json.from_string (text) : null;
                if (node != null && node.get_node_type () == OBJECT) {
                    return node.dup_object ();
                }
            } catch (Error e) {
                warning ("Unreadable server configuration: %s", e.message);
            }
            return new Json.Object ();
        }

        public bool get_option (string key) {
            var member = configuration ().get_member (key);
            return member != null && member.get_value_type () == typeof (bool) && member.get_boolean ();
        }

        /* Everything else in the configuration stays as it is */
        public async void set_option (string key, bool on) {
            if (!running) {
                return;
            }

            var object = configuration ();
            object.set_boolean_member (key, on);
            var node = new Json.Node (OBJECT);
            node.set_object (object);
            try {
                yield proxy.call (
                    "org.freedesktop.DBus.Properties.Set",
                    new Variant ("(ssv)", BUS_NAME, "JsonConfiguration", new Variant.string (Json.to_string (node, false))),
                    DBusCallFlags.NONE, -1, null
                );
            } catch (Error e) {
                DBusError.strip_remote_error (e);
                failed ("Settings", e.message);
            }
        }

        public async void call (string method, Variant? parameters = null) {
            if (!running) {
                return;
            }

            try {
                yield proxy.call (method, parameters, DBusCallFlags.NONE, -1, null);
            } catch (Error e) {
                DBusError.strip_remote_error (e);
                failed (method, e.message);
            }
        }
    }

    /** The server's user unit: on means started now and at each sign-in. */
    public class Service : Object {
        public async bool enabled () {
            return yield run ({ "systemctl", "--user", "--quiet", "is-enabled", UNIT });
        }

        public async bool set_enabled (bool on) {
            return yield run ({ "systemctl", "--user", on ? "enable" : "disable", "--now", UNIT });
        }

        private async bool run (string[] argv) {
            try {
                var process = new Subprocess.newv (argv, SubprocessFlags.STDOUT_SILENCE | SubprocessFlags.STDERR_SILENCE);
                yield process.wait_async ();
                return process.get_successful ();
            } catch (Error e) {
                warning ("Could not run systemctl: %s", e.message);
                return false;
            }
        }
    }

    public static bool app_installed (string app_id) {
        unowned var system = Environment.get_variable ("FLATPAK_SYSTEM_DIR");
        string[] roots = {
            Path.build_filename (Environment.get_user_data_dir (), "flatpak"),
            system ?? "/var/lib/flatpak"
        };
        foreach (unowned var root in roots) {
            if (FileUtils.test (Path.build_filename (root, "app", app_id), FileTest.IS_DIR)) {
                return true;
            }
        }

        return false;
    }
}
