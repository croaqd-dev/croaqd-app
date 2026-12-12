// Tests for the security and privacy fixes: oversized config files, temp
// files planted as links, and keeping the home folder and the real guitar
// address off the screen. Run with: c3c test
module croaqd::security_test;
import croaqd, croaqd::app_test, croaqd::model, std::io, std::os::env;

extern fn CInt c_symlink(ZString target, ZString link) @cname("symlink");

const String DIR = "/tmp/croaqd_security_test";

fn void huge_config_files_are_refused() @test
{
	(void)path::mkdir(DIR, true);
	String p = DIR +++ "/huge.croaqd";
	File f = file::open(p, "wb")!!;
	io::fprintn(&f, "# croaqd guitar configuration")!!;
	char[4096] junk;
	foreach (&c : junk) *c = '#';
	for (int i = 0; i < 300; i++) f.write(&junk)!!;   // 1.2 MB of comments
	f.close()!!;
	GuitarSettings s = model::defaults();
	assert(@catch(model::load_file(p, &s)) == model::BAD_FILE);
}

fn void saving_never_writes_through_a_planted_link() @test
{
	(void)path::mkdir(DIR, true);
	const String VICTIM = DIR +++ "/victim.txt";
	const String TARGET = DIR +++ "/target.croaqd";
	String victim = VICTIM;
	String target = TARGET;
	file::save(victim, "precious")!!;
	(void)file::delete(target);
	(void)file::delete(TARGET +++ ".tmp");
	assert(c_symlink(VICTIM, TARGET +++ ".tmp") == 0);
	GuitarSettings s = model::defaults();
	model::save_file(target, &s)!!;
	@pool()
	{
		assert((String)file::load_temp(victim)!! == "precious", "The link's target is untouched");
	};
	GuitarSettings loaded;
	model::load_file(target, &loaded)!!;
}

fn void home_folder_is_shown_as_a_tilde() @test
{
	String old = env::tget_var("HOME") ?? "";
	defer env::set_var("HOME", old);
	env::set_var("HOME", "/home/alice");
	@pool()
	{
		assert(croaqd::tilde("/home/alice/.config/croaqd/backups/g.croaqd") == "~/.config/croaqd/backups/g.croaqd");
		assert(croaqd::tilde("/home/alice") == "~");
		assert(croaqd::tilde("/home/alicex/file") == "/home/alicex/file", "Only the whole folder name matches");
		assert(croaqd::tilde("/tmp/file") == "/tmp/file");
		env::set_var("HOME", "/home/alice/");
		assert(croaqd::tilde("/home/alice/x") == "~/x", "A trailing slash on HOME is fine");
	};
}

fn void backup_notes_never_show_the_home_folder() @test
{
	app_test::fresh_live();
	defer app_test::fresh();
	croaqd::app.writes_allowed = true;
	croaqd::app.settings.led_preset = 3;
	croaqd::sync_to_guitar();
	assert(croaqd::app.backup_saved);
	@pool()
	{
		String shown = croaqd::tilde(croaqd::app.backup_path);
		assert(shown.starts_with("~/.config/croaqd/backups/"));
		assert(!shown.contains(app_test::HOME));
	};
}

fn void the_demo_shows_a_made_up_address() @test
{
	assert(croaqd::DEMO_ADDRESS == "AA:BB:CC:DD:EE:FF");
}
