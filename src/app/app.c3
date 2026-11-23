// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
module mtrain::app;
import mtrain::gfx, mtrain::gfx::png, mtrain::store::paths;
import std::io, std::math;

<* Command-line options. *>
struct Options
{
	String selftest;   // name of a visual self-test scene, "" = normal run
	String screenshot; // write a PNG of the final frame here
	int frames;        // exit after this many frames (0 = run until closed)
	int width, height;
}

fn Options parse_args(String[] args)
{
	Options o = { .width = 1280, .height = 720 };
	for (sz i = 1; i < args.len; i++)
	{
		String a = args[i];
		bool has_next = i + 1 < args.len;
		switch (a)
		{
			case "--selftest": if (has_next) o.selftest = args[++i];
			case "--screenshot": if (has_next) o.screenshot = args[++i];
			case "--frames": if (has_next) o.frames = args[++i].to_int() ?? 0;
			case "--size":
				if (has_next)
				{
					String[] parts = args[++i].tsplit("x");
					if (parts.len == 2)
					{
						o.width = parts[0].to_int() ?? 1280;
						o.height = parts[1].to_int() ?? 720;
					}
				}
			default:
				io::eprintfn("unknown argument: %s", a);
		}
	}
	if (o.selftest.len > 0 && o.frames == 0) o.frames = 3;
	return o;
}

fn int run(String[] args)
{
	Options opt = parse_args(args);
	Window* win = gfx::create("mtrain", opt.width, opt.height)!!;
	defer win.destroy();
	Renderer r;
	if (catch err = r.init())
	{
		io::eprintfn("renderer init failed: %s", err);
		return 1;
	}
	defer r.destroy();

	Fonts fonts;
	if (catch err = fonts.load())
	{
		io::eprintfn("loading fonts failed: %s", err);
		return 1;
	}
	defer fonts.destroy();

	FrameLimiter limiter;
	// D30: vsync off, cap at monitor refresh rate + 100 by default.
	limiter.set_fps((double)(win.refresh_rate() + 100));

	int frame = 0;
	while (!win.should_close())
	{
		win.poll();
		r.begin_frame(win.fb_w, win.fb_h, win.content_scale, gfx::rgba(18, 18, 28));
		draw_scene(&r, &fonts, opt.selftest, frame);
		frame++;
		bool last = opt.frames > 0 && frame >= opt.frames;
		if (last && opt.screenshot.len > 0)
		{
			char[] pixels = r.read_pixels(mem);
			defer free(pixels);
			if (catch err = png::write_rgba(opt.screenshot, win.fb_w, win.fb_h, pixels))
			{
				io::eprintfn("screenshot failed: %s", err);
			}
			else
			{
				io::printfn("screenshot written: %s (%dx%d)", opt.screenshot, win.fb_w, win.fb_h);
			}
		}
		r.end_frame();
		win.swap();
		if (last) break;
		limiter.wait();
	}
	return 0;
}

fn void draw_scene(Renderer* r, Fonts* fonts, String name, int frame)
{
	switch (name)
	{
		case "text":
			draw_text_test(r, fonts);
		case "renderer":
		default:
			draw_renderer_test(r);
	}
}

<* Visual test for step (a): gradients, rounded rects, outlines, circles, lines, clipping. *>
fn void draw_renderer_test(Renderer* r)
{
	float w = r.view_w;
	float h = r.view_h;
	r.rect_gradient({ 0, 0, w, h }, gfx::rgba(40, 30, 70), gfx::rgba(12, 12, 20));
	r.rect({ 40, 40, 200, 120 }, gfx::rgba(230, 70, 90));
	r.rounded_rect({ 280, 40, 200, 120 }, 24, gfx::rgba(255, 102, 170));
	r.rounded_rect({ 520, 40, 200, 120 }, 24, gfx::rgba(120, 200, 255), 4);
	r.circle(860, 100, 60, gfx::rgba(255, 220, 90));
	r.circle(1020, 100, 60, gfx::rgba(255, 255, 255), 6);
	for (int i = 0; i < 12; i++)
	{
		float a = i * (float)math::PI / 12;
		r.line(160, 340, 160 + math::cos(a) * 120, 340 + math::sin(a) * 120, 3, gfx::rgba(255, 255, 255, 200));
	}
	// Clipping: a big circle clipped to a box.
	r.rect({ 400, 220, 300, 240 }, gfx::rgba(255, 255, 255, 30));
	r.push_clip({ 400, 220, 300, 240 });
	r.circle(550, 340, 180, gfx::rgba(80, 220, 140));
	r.pop_clip();
	// Translucent overlap.
	r.rounded_rect({ 760, 240, 260, 160 }, 16, gfx::rgba(255, 102, 170, 160));
	r.rounded_rect({ 840, 300, 260, 160 }, 16, gfx::rgba(120, 200, 255, 160));
	// Small rounded "pills" like UI buttons.
	for (int i = 0; i < 6; i++)
	{
		r.rounded_rect({ 40 + i * 190.0f, 560, 170, 44 }, 22, gfx::rgba(60, 60, 90).mix(gfx::rgba(255, 102, 170), i / 5.0f));
	}
}
