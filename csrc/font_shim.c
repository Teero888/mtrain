// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
// Thin wrapper around stb_truetype so the C3 side never has to mirror stbtt_fontinfo's layout.
#include <math.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#ifndef _WIN32
#include <strings.h>
#endif
#include "stb_truetype.h"
#if defined(__linux__) && !defined(__ANDROID__)
#include <fontconfig/fontconfig.h>
#endif

typedef struct MtFont
{
	stbtt_fontinfo info;
} MtFont;

// index: face number inside a font collection (.ttc), 0 for single fonts.
MtFont* mt_font_load(const unsigned char* data, int len, int index)
{
	(void)len;
	MtFont* f = (MtFont*)calloc(1, sizeof(MtFont));
	if (!f) return 0;
	int offset = stbtt_GetFontOffsetForIndex(data, index);
	if (offset < 0 || !stbtt_InitFont(&f->info, data, offset))
	{
		free(f);
		return 0;
	}
	return f;
}

void mt_font_free(MtFont* f) { free(f); }

float mt_font_scale_for_em(MtFont* f, float pixels) { return stbtt_ScaleForMappingEmToPixels(&f->info, pixels); }

void mt_font_vmetrics(MtFont* f, int* ascent, int* descent, int* line_gap)
{
	stbtt_GetFontVMetrics(&f->info, ascent, descent, line_gap);
}

int mt_font_glyph_index(MtFont* f, int codepoint) { return stbtt_FindGlyphIndex(&f->info, codepoint); }

void mt_font_glyph_hmetrics(MtFont* f, int glyph, int* advance, int* lsb)
{
	stbtt_GetGlyphHMetrics(&f->info, glyph, advance, lsb);
}

int mt_font_kern(MtFont* f, int g1, int g2) { return stbtt_GetGlyphKernAdvance(&f->info, g1, g2); }

int mt_font_glyph_box(MtFont* f, int glyph, int* x0, int* y0, int* x1, int* y1)
{
	return stbtt_GetGlyphBox(&f->info, glyph, x0, y0, x1, y1);
}

// ---------------------------------------------------------------------------------------------
// Own SDF generator. stbtt_GetGlyphSDF ignores cubic curves, which breaks CFF/OpenType fonts such as
// Bravura, so outlines (lines, quadratic and cubic curves) are flattened into line segments here and the
// distance field is computed directly. Conventions match stbtt_GetGlyphSDF: the bitmap's top-left is at
// (xoff, yoff) pixels from the pen on the baseline (y down), values are onedge + signed distance * dist_scale.

typedef struct { float x0, y0, x1, y1; } MtSeg;

typedef struct
{
	MtSeg* segs;
	int count, cap;
} MtSegList;

static void seg_add(MtSegList* l, float x0, float y0, float x1, float y1)
{
	if (x0 == x1 && y0 == y1) return;
	if (l->count == l->cap)
	{
		l->cap = l->cap ? l->cap * 2 : 256;
		l->segs = (MtSeg*)realloc(l->segs, sizeof(MtSeg) * l->cap);
	}
	l->segs[l->count++] = (MtSeg){ x0, y0, x1, y1 };
}

static int curve_steps(float deviation)
{
	int n = 1 + (int)(sqrtf(deviation) * 2.0f);
	return n > 64 ? 64 : n;
}

static void seg_quad(MtSegList* l, float x0, float y0, float cx, float cy, float x1, float y1)
{
	int n = curve_steps(fabsf(x0 - 2 * cx + x1) + fabsf(y0 - 2 * cy + y1));
	float px = x0, py = y0;
	for (int i = 1; i <= n; i++)
	{
		float t = (float)i / n, u = 1 - t;
		float x = u * u * x0 + 2 * u * t * cx + t * t * x1;
		float y = u * u * y0 + 2 * u * t * cy + t * t * y1;
		seg_add(l, px, py, x, y);
		px = x; py = y;
	}
}

static void seg_cubic(MtSegList* l, float x0, float y0, float c1x, float c1y, float c2x, float c2y, float x1, float y1)
{
	float d1 = fabsf(x0 - 2 * c1x + c2x) + fabsf(y0 - 2 * c1y + c2y);
	float d2 = fabsf(c1x - 2 * c2x + x1) + fabsf(c1y - 2 * c2y + y1);
	int n = curve_steps((d1 > d2 ? d1 : d2) * 1.5f);
	float px = x0, py = y0;
	for (int i = 1; i <= n; i++)
	{
		float t = (float)i / n, u = 1 - t;
		float x = u * u * u * x0 + 3 * u * u * t * c1x + 3 * u * t * t * c2x + t * t * t * x1;
		float y = u * u * u * y0 + 3 * u * u * t * c1y + 3 * u * t * t * c2y + t * t * t * y1;
		seg_add(l, px, py, x, y);
		px = x; py = y;
	}
}

// Non-zero winding number of the outline around (qx, qy): a ray towards +x, half-open in y.
static int winding_at(const MtSegList* l, float qx, float qy)
{
	int winding = 0;
	for (int s = 0; s < l->count; s++)
	{
		MtSeg g = l->segs[s];
		if ((g.y0 <= qy && g.y1 > qy) || (g.y1 <= qy && g.y0 > qy))
		{
			float xi = g.x0 + (qy - g.y0) / (g.y1 - g.y0) * (g.x1 - g.x0);
			if (xi > qx) winding += g.y1 > g.y0 ? 1 : -1;
		}
	}
	return winding;
}

// The parts of the outline that are its real boundary. Fonts often build a glyph from overlapping contours (a stem and
// the arch of an "m", the flag and stem of a "1"); the edges inside the overlap are no boundary, and measuring the
// distance to them put grey specks into the glyph. The outline is cut into pieces of at most half a pixel, and a piece
// is kept when one side of it is inside the glyph and the other outside; a segment's kept pieces in a row stay one
// segment.
static MtSegList boundary_pieces(const MtSegList* l)
{
	MtSegList out = { 0, 0, 0 };
	const float eps = 0.05f;
	for (int s = 0; s < l->count; s++)
	{
		MtSeg g = l->segs[s];
		float dx = g.x1 - g.x0, dy = g.y1 - g.y0;
		float len = sqrtf(dx * dx + dy * dy);
		if (len <= 0) continue;
		float nx = -dy / len * eps, ny = dx / len * eps;
		int n = (int)ceilf(len / 0.5f);
		int run = -1; // first piece of the boundary run being collected (-1: none)
		for (int k = 0; k <= n; k++)
		{
			int keep = 0;
			if (k < n)
			{
				float mx = g.x0 + dx * (k + 0.5f) / n, my = g.y0 + dy * (k + 0.5f) / n;
				keep = (winding_at(l, mx + nx, my + ny) != 0) != (winding_at(l, mx - nx, my - ny) != 0);
			}
			if (keep && run < 0) run = k;
			if (!keep && run >= 0)
			{
				// Consecutive boundary pieces go back in as one segment (the distance loop costs per segment).
				float t0 = (float)run / n, t1 = (float)k / n;
				seg_add(&out, g.x0 + dx * t0, g.y0 + dy * t0, g.x0 + dx * t1, g.y0 + dy * t1);
				run = -1;
			}
		}
	}
	return out;
}

// Returns a malloc'ed bitmap (free with mt_font_free_bitmap), or 0 for glyphs without an outline.
unsigned char* mt_font_glyph_sdf(MtFont* f, float scale, int glyph, int padding, unsigned char onedge,
                                 float dist_scale, int* w, int* h, int* xoff, int* yoff)
{
	*w = *h = *xoff = *yoff = 0;
	int bx0, by0, bx1, by1;
	if (!stbtt_GetGlyphBox(&f->info, glyph, &bx0, &by0, &bx1, &by1)) return 0;
	stbtt_vertex* v = 0;
	int nv = stbtt_GetGlyphShape(&f->info, glyph, &v);
	if (nv <= 0) return 0;

	MtSegList l = { 0, 0, 0 };
	float px = 0, py = 0, sx = 0, sy = 0;
	int open = 0;
	for (int i = 0; i < nv; i++)
	{
		float x = v[i].x * scale, y = -v[i].y * scale;
		switch (v[i].type)
		{
			case STBTT_vmove:
				if (open) seg_add(&l, px, py, sx, sy); // close the previous contour
				sx = x; sy = y; open = 1;
				break;
			case STBTT_vline:
				seg_add(&l, px, py, x, y);
				break;
			case STBTT_vcurve:
				seg_quad(&l, px, py, v[i].cx * scale, -v[i].cy * scale, x, y);
				break;
			case STBTT_vcubic:
				seg_cubic(&l, px, py, v[i].cx * scale, -v[i].cy * scale, v[i].cx1 * scale, -v[i].cy1 * scale, x, y);
				break;
		}
		px = x; py = y;
	}
	if (open) seg_add(&l, px, py, sx, sy);
	stbtt_FreeShape(&f->info, v);
	if (l.count == 0) { free(l.segs); return 0; }

	int ix0 = (int)floorf(bx0 * scale) - padding;
	int iy0 = (int)floorf(-by1 * scale) - padding;
	int ix1 = (int)ceilf(bx1 * scale) + padding;
	int iy1 = (int)ceilf(-by0 * scale) + padding;
	int bw = ix1 - ix0, bh = iy1 - iy0;
	unsigned char* out = (unsigned char*)malloc((size_t)bw * bh);
	if (!out) { free(l.segs); return 0; }
	// Distances to the boundary only; inside or outside from the whole outline.
	MtSegList edge = boundary_pieces(&l);
	const MtSegList* dist = edge.count > 0 ? &edge : &l;

	for (int j = 0; j < bh; j++)
	{
		float qy = iy0 + j + 0.5f;
		for (int i = 0; i < bw; i++)
		{
			float qx = ix0 + i + 0.5f;
			float best = 1e30f;
			for (int s = 0; s < dist->count; s++)
			{
				MtSeg g = dist->segs[s];
				// Squared distance from the pixel centre to the segment.
				float dx = g.x1 - g.x0, dy = g.y1 - g.y0;
				float len2 = dx * dx + dy * dy;
				float t = len2 > 0 ? ((qx - g.x0) * dx + (qy - g.y0) * dy) / len2 : 0;
				t = t < 0 ? 0 : (t > 1 ? 1 : t);
				float ex = g.x0 + t * dx - qx, ey = g.y0 + t * dy - qy;
				float d2 = ex * ex + ey * ey;
				if (d2 < best) best = d2;
			}
			int winding = winding_at(&l, qx, qy);
			float d = sqrtf(best);
			float val = onedge + (winding != 0 ? d : -d) * dist_scale;
			out[(size_t)j * bw + i] = (unsigned char)(val < 0 ? 0 : (val > 255 ? 255 : val));
		}
	}
	free(l.segs);
	free(edge.segs);
	*w = bw; *h = bh; *xoff = ix0; *yoff = iy0;
	return out;
}

void mt_font_free_bitmap(unsigned char* bitmap) { free(bitmap); }

// ---------------------------------------------------------------------------------------------
// D117: the last fallback is an installed font that has the character, found through fontconfig. Prefers a
// regular upright sans-serif; skips colour (bitmap emoji) fonts and formats stb_truetype can't read.
// Returns 1 and the file + face index, or 0.

#if defined(__linux__) && !defined(__ANDROID__)
int mt_fc_find(unsigned int codepoint, char* path, int path_len, int* index)
{
	static int ready = 0;
	if (!ready)
	{
		if (!FcInit()) return 0;
		ready = 1;
	}
	FcPattern* pat = FcPatternCreate();
	FcCharSet* cs = FcCharSetCreate();
	FcCharSetAddChar(cs, codepoint);
	FcPatternAddCharSet(pat, FC_CHARSET, cs);
	FcPatternAddBool(pat, FC_SCALABLE, FcTrue);
	FcPatternAddString(pat, FC_FAMILY, (const FcChar8*)"sans-serif");
	FcPatternAddInteger(pat, FC_WEIGHT, FC_WEIGHT_REGULAR);
	FcPatternAddInteger(pat, FC_SLANT, FC_SLANT_ROMAN);
	FcConfigSubstitute(0, pat, FcMatchPattern);
	FcDefaultSubstitute(pat);
	FcResult res;
	FcFontSet* set = FcFontSort(0, pat, FcFalse, 0, &res);
	int found = 0;
	for (int i = 0; set && i < set->nfont && !found; i++)
	{
		FcPattern* f = set->fonts[i];
		FcCharSet* fcs;
		FcChar8* file;
		FcBool color = FcFalse;
		int idx = 0;
		if (FcPatternGetCharSet(f, FC_CHARSET, 0, &fcs) != FcResultMatch || !FcCharSetHasChar(fcs, codepoint)) continue;
		if (FcPatternGetBool(f, FC_COLOR, 0, &color) == FcResultMatch && color) continue;
		if (FcPatternGetString(f, FC_FILE, 0, &file) != FcResultMatch) continue;
		const char* ext = strrchr((const char*)file, '.');
		if (!ext || (strcasecmp(ext, ".ttf") && strcasecmp(ext, ".otf") && strcasecmp(ext, ".ttc") && strcasecmp(ext, ".otc"))) continue;
		if (strlen((const char*)file) + 1 > (size_t)path_len) continue;
		FcPatternGetInteger(f, FC_INDEX, 0, &idx);
		strcpy(path, (const char*)file);
		*index = idx & 0xFFFF; // upper bits select a named instance of a variable font, which stb can't use
		found = 1;
	}
	if (set) FcFontSetDestroy(set);
	FcCharSetDestroy(cs);
	FcPatternDestroy(pat);
	return found;
}
#elif defined(__ANDROID__)
// Android has no fontconfig: look through /system/fonts, the sans-serif families (Roboto, Noto Sans) first.
#include <dirent.h>
#include <fcntl.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

static int android_font_has(const char* file, unsigned int codepoint, int* index)
{
	int fd = open(file, O_RDONLY);
	if (fd < 0) return 0;
	struct stat st;
	int found = 0;
	if (fstat(fd, &st) == 0 && st.st_size > 0)
	{
		unsigned char* data = mmap(NULL, (size_t)st.st_size, PROT_READ, MAP_PRIVATE, fd, 0);
		if (data != MAP_FAILED)
		{
			int faces = stbtt_GetNumberOfFonts(data);
			for (int i = 0; i < (faces > 0 ? faces : 1) && !found; i++)
			{
				int off = stbtt_GetFontOffsetForIndex(data, i);
				stbtt_fontinfo info;
				if (off >= 0 && stbtt_InitFont(&info, data, off) && stbtt_FindGlyphIndex(&info, (int)codepoint))
				{
					*index = i;
					found = 1;
				}
			}
			munmap(data, (size_t)st.st_size);
		}
	}
	close(fd);
	return found;
}

static int android_font_ok(const char* name, int preferred)
{
	const char* ext = strrchr(name, '.');
	if (!ext || (strcasecmp(ext, ".ttf") && strcasecmp(ext, ".otf") && strcasecmp(ext, ".ttc"))) return 0;
	if (strstr(name, "Emoji") || strstr(name, "Mono") || strstr(name, "Serif")) return 0; // colour bitmaps, styles
	int sans = strncmp(name, "Roboto", 6) == 0 || strncmp(name, "NotoSans", 8) == 0;
	return preferred ? sans : !sans;
}

int mt_fc_find(unsigned int codepoint, char* path, int path_len, int* index)
{
	static const char* dir = "/system/fonts";
	for (int pass = 1; pass >= 0; pass--)
	{
		DIR* d = opendir(dir);
		if (!d) return 0;
		struct dirent* e;
		while ((e = readdir(d)))
		{
			if (!android_font_ok(e->d_name, pass)) continue;
			char file[512];
			snprintf(file, sizeof(file), "%s/%s", dir, e->d_name);
			if ((int)strlen(file) + 1 > path_len) continue;
			if (android_font_has(file, codepoint, index))
			{
				strcpy(path, file);
				closedir(d);
				return 1;
			}
		}
		closedir(d);
	}
	return 0;
}
#elif defined(_WIN32)
// D352: Windows has no fontconfig either: look through the system fonts folder (%WINDIR%\Fonts) and the per-user one
// (%LOCALAPPDATA%\Microsoft\Windows\Fonts), Segoe UI and the other Windows UI fonts for each script first.
#define WIN32_LEAN_AND_MEAN
#include <windows.h>

// Upright regular faces, tried in this order before any other font.
static const wchar_t* const win_preferred[] = {
	L"segoeui.ttf", L"seguisym.ttf", L"seguihis.ttf", L"seguiemj.ttf", L"Nirmala.ttc", L"Nirmala.ttf",
	L"ebrima.ttf", L"msyh.ttc", L"YuGothR.ttc", L"malgun.ttf", L"leelawui.ttf", L"javatext.ttf", L"mmrtext.ttf",
	L"himalaya.ttf", L"taile.ttf", L"ntailu.ttf", L"phagspa.ttf", L"monbaiti.ttf", L"msyi.ttf", L"gadugi.ttf",
	L"micross.ttf", L"arial.ttf",
};

static int win_font_has(const wchar_t* file, unsigned int codepoint, int* index)
{
	HANDLE fh = CreateFileW(file, GENERIC_READ, FILE_SHARE_READ, NULL, OPEN_EXISTING, FILE_ATTRIBUTE_NORMAL, NULL);
	if (fh == INVALID_HANDLE_VALUE) return 0;
	int found = 0;
	LARGE_INTEGER size;
	if (GetFileSizeEx(fh, &size) && size.QuadPart > 0)
	{
		HANDLE map = CreateFileMappingW(fh, NULL, PAGE_READONLY, 0, 0, NULL);
		if (map)
		{
			const unsigned char* data = (const unsigned char*)MapViewOfFile(map, FILE_MAP_READ, 0, 0, 0);
			if (data)
			{
				int faces = stbtt_GetNumberOfFonts(data);
				for (int i = 0; i < (faces > 0 ? faces : 1) && !found; i++)
				{
					int off = stbtt_GetFontOffsetForIndex(data, i);
					stbtt_fontinfo info;
					if (off >= 0 && stbtt_InitFont(&info, data, off) && stbtt_FindGlyphIndex(&info, (int)codepoint))
					{
						*index = i;
						found = 1;
					}
				}
				UnmapViewOfFile(data);
			}
			CloseHandle(map);
		}
	}
	CloseHandle(fh);
	return found;
}

static int win_font_ext_ok(const wchar_t* name)
{
	const wchar_t* ext = wcsrchr(name, L'.');
	return ext && (!_wcsicmp(ext, L".ttf") || !_wcsicmp(ext, L".otf") || !_wcsicmp(ext, L".ttc") || !_wcsicmp(ext, L".otc"));
}

// file in UTF-8 with "/" separators (as mtrain's paths, PV298); 0 if it does not fit.
static int win_return_path(const wchar_t* file, char* path, int path_len)
{
	int n = WideCharToMultiByte(CP_UTF8, 0, file, -1, path, path_len, NULL, NULL);
	if (n <= 0) return 0;
	for (char* c = path; *c; c++) if (*c == '\\') *c = '/';
	return 1;
}

static int win_preferred_name(const wchar_t* name)
{
	for (size_t i = 0; i < sizeof(win_preferred) / sizeof(win_preferred[0]); i++)
	{
		if (!_wcsicmp(name, win_preferred[i])) return 1;
	}
	return 0;
}

// The font folders: system, then per user (fonts installed without admin rights). Returns how many were found.
static int win_font_dirs(wchar_t dirs[2][MAX_PATH])
{
	int n = 0;
	wchar_t base[MAX_PATH];
	DWORD len = GetEnvironmentVariableW(L"WINDIR", base, MAX_PATH);
	if (len > 0 && len < MAX_PATH - 8) swprintf(dirs[n++], MAX_PATH, L"%ls\\Fonts", base);
	len = GetEnvironmentVariableW(L"LOCALAPPDATA", base, MAX_PATH);
	if (len > 0 && len < MAX_PATH - 32) swprintf(dirs[n++], MAX_PATH, L"%ls\\Microsoft\\Windows\\Fonts", base);
	return n;
}

int mt_fc_find(unsigned int codepoint, char* path, int path_len, int* index)
{
	wchar_t dirs[2][MAX_PATH];
	int ndirs = win_font_dirs(dirs);
	wchar_t file[MAX_PATH * 2];
	if (ndirs > 0)
	{
		for (size_t i = 0; i < sizeof(win_preferred) / sizeof(win_preferred[0]); i++)
		{
			swprintf(file, MAX_PATH * 2, L"%ls\\%ls", dirs[0], win_preferred[i]);
			if (win_font_has(file, codepoint, index)) return win_return_path(file, path, path_len);
		}
	}
	for (int d = 0; d < ndirs; d++)
	{
		wchar_t pattern[MAX_PATH + 4];
		swprintf(pattern, MAX_PATH + 4, L"%ls\\*", dirs[d]);
		WIN32_FIND_DATAW e;
		HANDLE find = FindFirstFileW(pattern, &e);
		if (find == INVALID_HANDLE_VALUE) continue;
		do
		{
			if (e.dwFileAttributes & FILE_ATTRIBUTE_DIRECTORY) continue;
			if (!win_font_ext_ok(e.cFileName)) continue;
			if (d == 0 && win_preferred_name(e.cFileName)) continue; // tried above
			swprintf(file, MAX_PATH * 2, L"%ls\\%ls", dirs[d], e.cFileName);
			if (win_font_has(file, codepoint, index))
			{
				FindClose(find);
				return win_return_path(file, path, path_len);
			}
		} while (FindNextFileW(find, &e));
		FindClose(find);
	}
	return 0;
}
#else
int mt_fc_find(unsigned int codepoint, char* path, int path_len, int* index)
{
	(void)codepoint; (void)path; (void)path_len; (void)index;
	return 0; // other platforms get their own lookup later (D117)
}
#endif
