// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Frame setup for the Dear ImGui developer overlay (debug builds only, D29/D37). Compiled into
// build/imgui/libmtimgui.a by scripts/build_imgui.sh; widgets are called from C3 through cimgui.
#include "imgui/imgui.h"
#include "imgui/backends/imgui_impl_glfw.h"
#include "imgui/backends/imgui_impl_opengl3.h"

struct GLFWwindow;

extern "C" bool mt_imgui_init(GLFWwindow* window)
{
	IMGUI_CHECKVERSION();
	ImGui::CreateContext();
	ImGuiIO& io = ImGui::GetIO();
	io.IniFilename = nullptr; // don't drop imgui.ini files into the working directory
	ImGui::StyleColorsDark();
	// install_callbacks = true chains to the callbacks mtrain installed before this call.
	if (!ImGui_ImplGlfw_InitForOpenGL(window, true)) return false;
	return ImGui_ImplOpenGL3_Init("#version 330 core");
}

extern "C" void mt_imgui_begin_frame()
{
	ImGui_ImplOpenGL3_NewFrame();
	ImGui_ImplGlfw_NewFrame();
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
	ImGui_ImplGlfw_Shutdown();
	ImGui::DestroyContext();
}
