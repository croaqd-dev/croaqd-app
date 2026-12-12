// config_files.c3: opening and saving .croaqd files with the system's file
// dialogs, and restoring croaqd's defaults. The file format itself is in
// model/config_file.c3. Results are shown as app.notice on the Guitar page.
module croaqd;
import tinyfd;
import croaqd::model, croaqd::protocol, croaqd::text;

// File > Save (Ctrl+S): ask where, then save.
fn void save_config()
{
	ZString[1] patterns = { "*.croaqd" };
	ZString picked = tinyfd::saveFileDialog("Save Guitar Configuration", "guitar.croaqd", 1,
		(ZString)(void*)&patterns, "croaqd configuration");
	if (!picked) return;  // Cancelled

	@pool()
	{
		String path = picked.str_view();
		if (!path.ends_with(".croaqd")) path = string::tformat("%s.croaqd", path);
		save_config_to(path);
	};
}

// Save the settings on screen. While connected, only once the guitar has
// answered every read, so the file never mixes in croaqd's defaults.
fn bool save_config_to(String path)
{
	if (live() && !protocol::fully_read(&app.status))
	{
		app.notice = read_incomplete() ? text::NOT_SAVED_INCOMPLETE : text::NOT_SAVED_READING;
		return false;
	}
	if (catch model::save_file(path, &app.settings))
	{
		app.notice = text::SAVE_FAILED;
		return false;
	}
	app.notice = text::SAVED;
	return true;
}

// File > Open (Ctrl+O): ask which file, then load it.
fn void load_config()
{
	ZString[2] patterns = { "*.croaqd", "*.croakd" };   // .croakd: files saved before the rename
	ZString picked = tinyfd::openFileDialog("Load Guitar Configuration", "", 2,
		(ZString)(void*)&patterns, "croaqd configuration", 0);
	if (!picked) return;  // Cancelled
	open_config(picked.str_view());
}

// Load a configuration file into croaqd. Opening a file never writes to the
// guitar by itself: Send Changes to Guitar is switched off, so sending the
// file takes a deliberate second step.
fn bool open_config(String path)
{
	if (catch model::load_file(path, &app.settings))
	{
		app.notice = text::NOT_A_CONFIG;
		return false;
	}
	app.writes_allowed = false;
	app.notice = live() ? text::LOADED_LIVE : text::LOADED;
	return true;
}

// Guitar page > All Settings > Restore Defaults. On a connected guitar the
// button mappings are kept (Reset Table on the Inputs page resets those).
fn void restore_all_defaults()
{
	GuitarSettings d = model::defaults();
	if (live())
	{
		d.mapping = app.settings.mapping;
		d.mapping2 = app.settings.mapping2;
	}
	app.settings = d;
	app.notice = live() ? text::DEFAULTS_KEPT_MAPPINGS : text::DEFAULTS_RESTORED;
}
