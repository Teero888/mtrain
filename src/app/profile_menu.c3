// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 D310-D315: profiles. mtrain opens with the last profile used. At the main menu's top left, the name of the profile
 playing slides open downwards when hovered (or clicked): the profiles (a click switches), and last "+ New profile",
 which becomes a name field. Right-click on a profile (or F2 / Delete on it) renames it in place or deletes it after
 its name is typed. See store/profiles.c3 for
 what a profile keeps.
*>
module mtrain::app;
import mtrain::gfx, mtrain::ui, mtrain::i18n, mtrain::store, mtrain::store::paths, glfw;
import std::io, std::math, std::collections::list;

enum ProfileEdit : char
{
	NONE,
	NEW,
	RENAME,
	DELETE,
}

struct ProfileMenu
{
	bool ready;
	List{Profile} list;
	bool open;          // opened by a click or the keyboard: stays open until closed (a hover opens it only while there)
	bool shown;         // open this frame (by the hover too)
	ProfileEdit edit;
	String target;      // the profile being renamed or deleted
	DString text;       // the name typed
	bool ctx_open;      // the right-click menu
	String ctx_id;
	float ctx_x, ctx_y;
}

const String PROFILE_FIELD = "##profile-field";

fn void ProfileMenu.free(&self)
{
	if (!self.ready) return;
	store::free_profiles(&self.list);
	if (self.target.ptr) free(self.target);
	if (self.ctx_id.ptr) free(self.ctx_id);
	self.text.free();
	self.ready = false;
}

<* The profile mtrain opens with: the one used last, else the first (made from what was there before, D313). *>
fn void? App.profile_open_startup(&self)
{
	String id = self.settings.profile;
	bool exists = false;
	@pool()
	{
		exists = id.len && file::is_dir(store::profile_dir(tmem, self.data_dir, id));
	};
	if (!exists)
	{
		String first = store::migrate_profiles(self.data_dir, self.library.songs_dir)!;
		free(self.settings.profile);
		self.settings.profile = first;
	}
	free(self.profile_dir);
	self.profile_dir = store::profile_dir(mem, self.data_dir, self.settings.profile);
	self.settings.load_personal(self.profile_dir);
	self.library.set_profile(self.profile_dir);
	if (self.opt.profile_menu)
	{
		self.profiles_load();
		self.profiles.open = true;
	}
}

<* The name of the profile playing. *>
fn String App.profile_name(&self)
{
	self.profiles_load();
	foreach (p : self.profiles.list) if (p.id == self.settings.profile) return p.name;
	return self.settings.profile;
}

fn void App.profiles_load(&self)
{
	ProfileMenu* pm = &self.profiles;
	if (pm.ready) return;
	pm.list = store::list_profiles(self.data_dir);
	pm.text.init(mem);
	pm.target = "".copy(mem);
	pm.ctx_id = "".copy(mem);
	pm.ready = true;
}

fn void App.profiles_reload(&self)
{
	ProfileMenu* pm = &self.profiles;
	if (!pm.ready) return self.profiles_load();
	store::free_profiles(&pm.list);
	pm.list = store::list_profiles(self.data_dir);
}

<*
 D312: another profile plays: the settings so far are saved to the one leaving; its personal settings, history,
 sight-reading statistics, favourites and last played are swapped for the other's.
*>
fn void App.profile_switch(&self, String id)
{
	if (id == self.settings.profile) return;
	if (self.play_screen.loaded)
	{
		self.play_save_options(); // the setup of the piece open belongs to the profile leaving
		self.play_screen.free();
	}
	if (catch err = self.settings.save(self.config_dir, self.profile_dir)) io::eprintfn("saving settings failed: %s", err);
	free(self.settings.profile);
	self.settings.profile = id.copy(mem);
	free(self.profile_dir);
	self.profile_dir = store::profile_dir(mem, self.data_dir, id);
	self.settings.switch_personal(self.profile_dir);
	self.settings_changed();
	if (self.settings_screen.color_text_init) self.reset_color_fields();
	self.history.free();
	self.history.load(self.profile_dir);
	self.library.set_profile(self.profile_dir);
	if (self.sight.ready)
	{
		self.sight.stats.free();
		self.sight.stats.init();
		self.sight.stats.load(self.profile_dir);
	}
	// The new one opens with mtrain next time.
	if (catch err = self.settings.save(self.config_dir, self.profile_dir)) io::eprintfn("saving settings failed: %s", err);
}

fn void App.profiles_close(&self)
{
	ProfileMenu* pm = &self.profiles;
	pm.open = false;
	pm.ctx_open = false;
	self.profiles_stop_edit();
}

fn void App.profiles_stop_edit(&self)
{
	ProfileMenu* pm = &self.profiles;
	pm.edit = NONE;
	pm.text.clear();
	if (self.ui.focus == self.ui.id(PROFILE_FIELD)) self.ui.focus = 0;
}

<* A name field in place of a row: a new profile, a rename (the name in it) or a delete (empty: the name is typed). *>
fn void App.profiles_start_edit(&self, ProfileEdit edit, String id = "")
{
	ProfileMenu* pm = &self.profiles;
	pm.ctx_open = false;
	pm.edit = edit;
	String copy = id.copy(mem);
	free(pm.target);
	pm.target = copy;
	pm.text.clear();
	if (edit == RENAME) foreach (p : pm.list) if (p.id == copy) pm.text.append(p.name);
	self.ui.focus_text(PROFILE_FIELD, edit == RENAME); // drawn next frame (a click this frame would take the focus away)
}

<* Enter in the field. *>
fn void App.profiles_submit(&self)
{
	ProfileMenu* pm = &self.profiles;
	String name = pm.text.str_view().trim();
	switch (pm.edit)
	{
		case NEW:
			if (!name.len) return;
			String? id = store::create_profile(self.data_dir, name);
			if (catch err = id)
			{
				io::eprintfn("creating a profile failed: %s", err);
				return;
			}
			defer free(id);
			self.profiles_reload();
			self.profile_switch(id);
			self.profiles_close();
		case RENAME:
			if (name.len)
			{
				if (catch err = store::rename_profile(self.data_dir, pm.target, name)) io::eprintfn("renaming the profile failed: %s", err);
				self.profiles_reload();
			}
			self.profiles_stop_edit();
		case DELETE:
			// D315: only the exact name deletes it; never the only profile.
			String target_name;
			foreach (p : pm.list) if (p.id == pm.target) target_name = p.name;
			if (!target_name.len || pm.text.str_view() != target_name || pm.list.len() < 2) return;
			String id = pm.target.tcopy();
			if (id == self.settings.profile)
			{
				// The one playing: the first other one plays.
				foreach (p : pm.list)
				{
					if (p.id == id) continue;
					self.profile_switch(p.id.tcopy());
					break;
				}
			}
			if (catch err = store::delete_profile(self.data_dir, id)) io::eprintfn("deleting the profile failed: %s", err);
			self.profiles_reload();
			self.profiles_stop_edit();
		case NONE:
			break;
	}
}

<* Pause/back on the main menu: closes the right-click menu, else the field, else the dropdown. False: nothing open. *>
fn bool App.profiles_back(&self)
{
	ProfileMenu* pm = &self.profiles;
	if (pm.ctx_open)
	{
		pm.ctx_open = false;
	}
	else if (pm.edit != NONE)
	{
		self.profiles_stop_edit();
	}
	else if (pm.open)
	{
		self.profiles_close();
	}
	else
	{
		return false;
	}
	return true;
}

const float PROFILE_MENU_W = 280;

<* What the profile menu at (x, y) covers now (the name, and the list while shown). *>
fn gfx::Rect App.profile_menu_rect(&self, float x, float y)
{
	ProfileMenu* pm = &self.profiles;
	float row = self.ui.theme.widget_h;
	if (!pm.shown) return { x, y, PROFILE_MENU_W, row };
	float full_h = 16 + (row + self.ui.theme.spacing) * (float)(pm.list.len() + 1) - self.ui.theme.spacing;
	return { x, y, PROFILE_MENU_W, row + full_h };
}

<* A row of a dropdown or popup menu: no background; a rounded highlight when hovered or selected. True when clicked. *>
fn bool App.menu_row(&self, String label, bool selected)
{
	Ui* u = &self.ui;
	ulong id = u.id(label);
	gfx::Rect r = u.next_rect(0, u.theme.widget_h);
	bool clicked = u.clickable(id, r, display_name(label));
	float hover = u.animate(id, u.mouse_over(r) ? 1 : 0);
	if (selected)
	{
		self.r.rounded_rect(r, u.theme.radius, u.theme.accent.with_alpha(0.35f + 0.15f * hover));
	}
	else if (hover > 0.01f)
	{
		self.r.rounded_rect(r, u.theme.radius, u.theme.accent.with_alpha(0.2f * hover));
	}
	u.text_in(&self.fonts.regular, display_name(label), { r.x + 16, r.y, r.w - 16, r.h }, u.theme.text_size, u.theme.text);
	u.nav_ring(id, r, u.theme.radius);
	return clicked;
}

fn String display_name(String label) @private
{
	if (try i = label.index_of("##")) return label[:i];
	return label;
}

<*
 D314: the profile playing at (x, y), sliding open downwards while hovered, after a click on it (until a click
 elsewhere or Esc), while a name is typed in it or its right-click menu is open. Drawn last on the main menu.
*>
fn void App.draw_profile_menu(&self, float x, float y)
{
	Ui* u = &self.ui;
	ProfileMenu* pm = &self.profiles;
	self.profiles_load();
	float w = PROFILE_MENU_W;
	float row = u.theme.widget_h;
	float pad = 8;
	gfx::Rect head = { x, y, w, row };
	float full_h = pad * 2 + (row + u.theme.spacing) * (float)(pm.list.len() + 1) - u.theme.spacing;
	gfx::Rect full = { x, y + row, w, full_h };
	// Open: hovered (the name or the list under it while shown), clicked, typing, right-click menu.
	gfx::Rect hover_area = { x, y, w, pm.shown ? row + full_h : row };
	bool hovered = u.mouse_over(hover_area);
	if (pm.open && u.in.pressed && !hovered && !pm.ctx_open) self.profiles_close();
	pm.shown = pm.open || hovered || pm.edit != NONE || pm.ctx_open;
	if (!pm.shown && pm.edit != NONE) self.profiles_stop_edit();
	float t = u.animate(u.id("##profile-slide"), pm.shown ? 1 : 0, 18);
	// One rounded shape in the colour of the other buttons: the name on top, growing downwards as the list slides out
	// (D314). The rows have no background of their own (only rounded highlights), so the slide shows no edges.
	float radius = 14;
	float list_h = math::round(full_h * t);
	gfx::Rect shape = { x, y, w, row + list_h };
	self.r.rounded_rect({ shape.x - 1, shape.y - 1, shape.w + 2, shape.h + 2 }, radius + 1, u.theme.border.with_alpha(u.theme.border.a / 255.0f * t));
	self.r.rounded_rect(shape, radius, u.theme.panel_hover.with_alpha(1));
	String label = string::tformat("%s##profile", self.profile_name());
	ulong head_id = u.id(label);
	bool clicked = u.clickable(head_id, head, display_name(label));
	float hover = u.animate(head_id, u.mouse_over(head) ? 1 : 0);
	if (hover > 0.01f) self.r.rounded_rect(head.shrink(4), radius - 4, u.theme.accent.with_alpha(0.3f * hover));
	u.text_in(&self.fonts.semibold, display_name(label), head, u.theme.text_size, u.theme.text, 0.5f);
	u.nav_ring(head_id, head, radius);
	if (clicked)
	{
		if (pm.open)
		{
			self.profiles_close();
		}
		else
		{
			self.profiles_reload();
			pm.open = true;
			u.nav_focus = u.id(string::tformat("##prof%s", self.settings.profile));
		}
	}
	if (t < 0.01f) return;
	gfx::Rect box = { full.x, full.y, full.w, list_h };
	ulong field = u.id(PROFILE_FIELD);
	if (pm.edit != NONE && u.focus != field && u.pending_focus != field) self.profiles_stop_edit(); // Esc or a click elsewhere
	self.r.push_clip({ box.x, box.y, box.w, math::max(0.0f, box.h - pad) }); // content never reaches the rounded bottom
	UiInput saved;
	bool blocked = pm.ctx_open || !pm.shown; // closing: no clicks on what slides away
	if (blocked) saved = u.suspend_input();
	u.push_layout({ full.x + pad, full.y + pad, full.w - pad * 2, full_h - pad * 2 });
	String ctx_target = "";
	bool changed = false;
	foreach (p : pm.list)
	{
		if (pm.edit != NONE && pm.edit != NEW && pm.target == p.id)
		{
			bool submitted;
			String hint = pm.edit == DELETE ? string::tformat(i18n::tr("profiles.type_to_delete"), p.name) : i18n::tr("profiles.name");
			u.text_input(PROFILE_FIELD, &pm.text, hint, &submitted);
			if (submitted)
			{
				self.profiles_submit();
				changed = true;
				break; // the list may have changed
			}
			continue;
		}
		bool current = p.id == self.settings.profile;
		String plabel = string::tformat("%s  %s##prof%s", current ? "✓" : "   ", p.name, p.id);
		Layout* l = u.layout();
		gfx::Rect r = { l.area.x, l.y, l.area.w, row };
		ulong id = u.id(plabel);
		if (self.menu_row(plabel, current))
		{
			String to = p.id.tcopy();
			self.profiles_close();
			self.profile_switch(to);
			changed = true;
			break;
		}
		if (u.in.right_pressed && u.mouse_over(r)) ctx_target = p.id;
		// F2 / Delete on the row with the keyboard focus.
		if (u.nav_focus == id && u.focus == 0)
		{
			for (int k = 0; k < u.in.key_count; k++)
			{
				if (u.in.keys[k].key == glfw::KEY_F2) self.profiles_start_edit(RENAME, p.id);
				if (u.in.keys[k].key == glfw::KEY_DELETE && pm.list.len() > 1) self.profiles_start_edit(DELETE, p.id);
			}
		}
	}
	if (!changed)
	{
		if (pm.edit == NEW)
		{
			bool submitted;
			u.text_input(PROFILE_FIELD, &pm.text, i18n::tr("profiles.name"), &submitted);
			if (submitted) self.profiles_submit();
		}
		else if (self.menu_row(string::tformat("+  %s##prof-new", i18n::tr("profiles.new")), false))
		{
			self.profiles_start_edit(NEW);
		}
	}
	u.pop_layout();
	if (blocked) u.resume_input(saved);
	self.r.pop_clip();
	if (changed) return;
	if (ctx_target.len)
	{
		pm.ctx_open = true;
		String copy = ctx_target.copy(mem);
		free(pm.ctx_id);
		pm.ctx_id = copy;
		pm.ctx_x = u.in.mx;
		pm.ctx_y = u.in.my;
		return;
	}
	if (!pm.ctx_open) return;
	// The right-click menu: Rename, Delete (not the only profile).
	float cw = 200;
	gfx::Rect cbox = { math::min(pm.ctx_x, self.r.view_w - cw - 8), pm.ctx_y, cw, pad * 2 + row * 2 + u.theme.spacing };
	if ((u.in.pressed || u.in.right_pressed) && !u.mouse_over(cbox))
	{
		pm.ctx_open = false;
		return;
	}
	self.r.rounded_rect({ cbox.x - 1, cbox.y - 1, cbox.w + 2, cbox.h + 2 }, u.theme.radius + 1, u.theme.border);
	self.r.rounded_rect(cbox, u.theme.radius, u.theme.panel.with_alpha(1));
	u.push_layout({ cbox.x + pad, cbox.y + pad, cbox.w - pad * 2, cbox.h - pad * 2 });
	String target = pm.ctx_id.tcopy();
	if (u.button(i18n::tr("profiles.rename"))) self.profiles_start_edit(RENAME, target);
	if (u.button(i18n::tr("profiles.delete"), 0, false, pm.list.len() < 2)) self.profiles_start_edit(DELETE, target);
	u.pop_layout();
}
