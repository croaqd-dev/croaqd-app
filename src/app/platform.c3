// platform.c3: the few things that differ between operating systems: where
// settings live, the home folder, the desktop's light or dark setting, and
// on Linux whether the window uses X11 or Wayland.
// Only Linux is tested; the macOS and Windows branches are a starting point.
module croaqd;
import std::io, std::os::env;
import croaqd::ui;

// C library calls that C3's standard library doesn't wrap.
extern fn CInt c_rename(ZString from, ZString to) @cname("rename");
extern fn void* c_popen(ZString cmd, ZString mode) @cname("popen");   // _popen on Windows, when ported
extern fn CInt c_pclose(void* f) @cname("pclose");
extern fn char* c_fgets(char* buf, CInt n, void* f) @cname("fgets");

// GLFW, built into libraylib, picks X11 or Wayland when the window opens.
// See packaging/build-raylib.sh for a build that has both.
extern fn void glfw_init_hint(CInt hint, CInt value) @cname("glfwInitHint");
const CInt GLFW_PLATFORM = 0x00050003;
const CInt GLFW_ANY_PLATFORM = 0x00060000;
const CInt GLFW_PLATFORM_WAYLAND = 0x00060003;
const CInt GLFW_PLATFORM_X11 = 0x00060004;

// Which display server to ask for (--x11 / --wayland).
const int DISPLAY_DEFAULT = 0;
const int DISPLAY_X11 = 1;
const int DISPLAY_WAYLAND = 2;

<*
 Choose X11 or Wayland before the window opens. X11 is the default whenever
 it's there (Xwayland included), because it's the tested path; native
 Wayland is opt-in with --wayland. With neither, GLFW picks.
*>
fn void choose_display_server(int wanted)
{
	$if env::LINUX:
	@pool()
	{
		bool has_x11 = @ok(env::tget_var("DISPLAY"));
		bool has_wayland = @ok(env::tget_var("WAYLAND_DISPLAY"));
		CInt platform = GLFW_ANY_PLATFORM;
		if (wanted == DISPLAY_WAYLAND && has_wayland) platform = GLFW_PLATFORM_WAYLAND;
		if (wanted != DISPLAY_WAYLAND && has_x11) platform = GLFW_PLATFORM_X11;
		if (wanted == DISPLAY_WAYLAND && !has_wayland) io::eprintn("croaqd: no Wayland session found, using X11");
		glfw_init_hint(GLFW_PLATFORM, platform);
	};
	$endif
}

// Run a fixed shell command and keep the start of its output in buf. Only
// ever called with constant commands: never pass it text that came from a
// file, the guitar or the user.
fn String run_capture(ZString cmd, char[] buf)
{
	void* f = c_popen(cmd, "r");
	if (!f) return "";
	usz len = 0;
	while (len + 1 < buf.len && c_fgets(&buf[len], (CInt)(buf.len - len), f))
	{
		while (len < buf.len && buf[len] != 0) len++;
	}
	c_pclose(f);
	return (String)buf[:len];
}

// The desktop's light or dark preference. Asks the freedesktop appearance
// portal first (KDE, GNOME and most other desktops provide it), then GNOME's
// own setting. Falls back to dark when the desktop doesn't say.
fn ui::Appearance system_appearance()
{
	$if env::WIN32:
	// Windows (not ported yet): read AppsUseLightTheme under
	// HKCU\Software\Microsoft\Windows\CurrentVersion\Themes\Personalize with RegGetValue.
	return DARK;
	$else
	char[512] buf;
	$if env::DARWIN:
	// macOS: AppleInterfaceStyle is "Dark" in dark mode and missing in light mode.
	return run_capture("defaults read -g AppleInterfaceStyle 2>/dev/null", &buf).contains("Dark") ? DARK : LIGHT;
	$else
	String portal = run_capture("dbus-send --session --print-reply=literal --reply-timeout=500 "
		"--dest=org.freedesktop.portal.Desktop /org/freedesktop/portal/desktop "
		"org.freedesktop.portal.Settings.ReadOne string:org.freedesktop.appearance string:color-scheme 2>/dev/null", &buf);
	if (portal.contains("uint32 1")) return DARK;
	if (portal.contains("uint32 2")) return LIGHT;
	String gnome = run_capture("gsettings get org.gnome.desktop.interface color-scheme 2>/dev/null", &buf);
	if (gnome.contains("prefer-light")) return LIGHT;
	return DARK;
	$endif
	$endif
}

// The user's home folder (USERPROFILE on Windows). Call inside @pool.
fn String? home_dir()
{
	$if env::WIN32:
	return env::tget_var("USERPROFILE");
	$else
	return env::tget_var("HOME");
	$endif
}

// Where croaqd keeps its settings, with no trailing slash. Call inside @pool.
//   Linux:   ~/.config/croaqd
//   macOS:   ~/Library/Application Support/croaqd
//   Windows: %APPDATA%\croaqd
fn String? config_dir()
{
	$if env::WIN32:
	String? appdata = env::tget_var("APPDATA");
	if (try appdata) return string::tformat("%s\\croaqd", appdata);
	return string::tformat("%s\\AppData\\Roaming\\croaqd", home_dir()!);
	$else
	$if env::DARWIN:
	return string::tformat("%s/Library/Application Support/croaqd", home_dir()!);
	$else
	return string::tformat("%s/.config/croaqd", home_dir()!);
	$endif
	$endif
}

// The app was called CROAKD before. Move its settings folder (the saved
// address and any backups) to the new name once, the first time croaqd runs.
// Only Linux builds were ever made under the old name.
fn void migrate_old_config()
{
	$if !env::LINUX:
	return;
	$endif
	@pool()
	{
		String? home = env::tget_var("HOME");
		if (catch home) return;
		String old_dir = string::tformat("%s/.config/croakd", home);
		String new_dir = string::tformat("%s/.config/croaqd", home);
		if (!file::is_dir(old_dir) || file::exists(new_dir)) return;
		if (c_rename(old_dir.zstr_tcopy(), new_dir.zstr_tcopy()) == 0)
		{
			io::eprintfn("croaqd: moved settings from %s to %s", old_dir, new_dir);
		}
	};
}

// A path with the home folder written as ~, for showing on screen and in
// logs without revealing the user's name. Call inside @pool.
fn String tilde(String path)
{
	String? home = home_dir();
	if (catch home) return path;
	home = home.trim_right("/").trim_right("\\");
	if (!home.len || !path.starts_with(home)) return path;
	if (path.len > home.len && path[home.len] != '/' && path[home.len] != '\\') return path;   // /home/al vs /home/alice
	return string::tformat("~%s", path[home.len..]);
}
