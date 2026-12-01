// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain;
import mtrain::app;

fn int main(String[] args) @feat(!WIN32)
{
	return app::run(args);
}

<* Windows: a GUI program (no console window opens with it), which needs a WinMain-style entry point. *>
fn int main(String[] args) @winmain @feat(WIN32)
{
	return app::run(args);
}

module mtrain @feat(ANDROID);
import mtrain::app;

<* Android: SDL's Java activity loads libmain.so and calls SDL_main on its own thread, which (unlike a program's
   main thread) gets no temp allocator by itself. *>
fn CInt sdl_main(CInt argc, ZString* argv) @export("SDL_main")
{
	CInt result;
	@pool_init(mem, 4 * 1024 * 1024)
	{
		String[] args = mem::temp_array(String, (usz)argc);
		for (int i = 0; i < argc; i++) args[i] = argv[i].str_view();
		result = (CInt)app::run(args);
	};
	return result;
}
