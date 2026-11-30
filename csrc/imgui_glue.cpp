// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Frame setup for the Dear ImGui developer overlay (debug builds only, D29/D37). Compiled into
// build/imgui/libmtimgui.a by scripts/build_imgui.sh; widgets are called from C3 through cimgui.
#include "imgui/imgui.h"
#include "imgui/backends/imgui_impl_sdl3.h"
#include "imgui/backends/imgui_impl_opengl3.h"

extern "C" bool mt_imgui_init(SDL_Window* window, void* gl_context)
{
	IMGUI_CHECKVERSION();
	ImGui::CreateContext();
	ImGuiIO& io = ImGui::GetIO();
	io.IniFilename = nullptr; // don't drop imgui.ini files into the working directory
	ImGui::StyleColorsDark();
	// mtrain's window hands every SDL event to mt_imgui_process_event (gfx::set_raw_event_hook).
	if (!ImGui_ImplSDL3_InitForOpenGL(window, gl_context)) return false;
	return ImGui_ImplOpenGL3_Init("#version 330 core");
}

extern "C" void mt_imgui_process_event(const SDL_Event* event) { ImGui_ImplSDL3_ProcessEvent(event); }

extern "C" void mt_imgui_begin_frame()
{
	ImGui_ImplOpenGL3_NewFrame();
	ImGui_ImplSDL3_NewFrame();
	ImGui::NewFrame();
}

extern "C" void mt_imgui_end_frame()
{
	ImGui::Render();
	ImGui_ImplOpenGL3_RenderDrawData(ImGui::GetDrawData());
}

extern "C" bool mt_imgui_wants_mouse() { return ImGui::GetIO().WantCaptureMouse; }
extern "C" bool mt_imgui_wants_keyboard() { return ImGui::GetIO().WantCaptureKeyboard; }

extern "C" void mt_imgui_shutdown()
{
	ImGui_ImplOpenGL3_Shutdown();
	ImGui_ImplSDL3_Shutdown();
	ImGui::DestroyContext();
}
