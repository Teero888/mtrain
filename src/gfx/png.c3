// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<* Minimal PNG writer (RGBA8, no filtering) used for screenshots and visual self-tests. *>
module mtrain::gfx::png;
import std::io, std::compression::deflate, std::hash::crc32, std::hash::adler32;

fn void put_u32_be(ByteWriter* w, uint v) @private
{
	char[4] b = { (char)(v >> 24), (char)(v >> 16), (char)(v >> 8), (char)v };
	(void)w.write(&b);
}

fn void put_chunk(ByteWriter* out, String type, char[] data) @private
{
	put_u32_be(out, (uint)data.len);
	Crc32 crc;
	crc.init();
	crc.update(type);
	crc.update(data);
	(void)out.write(type);
	(void)out.write(data);
	put_u32_be(out, crc.final());
}

<* Encodes top-down RGBA8 pixels into PNG bytes (allocated with allocator). *>
fn char[]? encode_rgba(Allocator allocator, int w, int h, char[] rgba)
{
	// Raw scanlines: filter byte 0 + row data.
	sz row = (sz)w * 4;
	char[] raw = mem::new_array(char, (row + 1) * h);
	defer free(raw);
	for (int y = 0; y < h; y++)
	{
		raw[(row + 1) * y] = 0;
		raw[(row + 1) * y + 1 : row] = rgba[row * y : row];
	}

	ByteWriter zw;
	zw.init(mem);
	defer (void)zw.destroy();
	char[2] zhdr = { 0x78, 0x01 };
	zw.write(&zhdr)!;
	Deflater d;
	d.init(mem, &zw);
	d.write(raw)!;
	d.close()!; // close() also frees the deflater's buffers
	put_u32_be(&zw, adler32::hash(raw));

	ByteWriter out;
	out.init(allocator);
	char[8] sig = { 0x89, 'P', 'N', 'G', '\r', '\n', 0x1a, '\n' };
	out.write(&sig)!;
	char[13] ihdr;
	ihdr[0] = (char)(w >> 24); ihdr[1] = (char)(w >> 16); ihdr[2] = (char)(w >> 8); ihdr[3] = (char)w;
	ihdr[4] = (char)(h >> 24); ihdr[5] = (char)(h >> 16); ihdr[6] = (char)(h >> 8); ihdr[7] = (char)h;
	ihdr[8] = 8;  // bit depth
	ihdr[9] = 6;  // colour type RGBA
	ihdr[10] = 0; // compression
	ihdr[11] = 0; // filter
	ihdr[12] = 0; // interlace
	put_chunk(&out, "IHDR", &ihdr);
	put_chunk(&out, "IDAT", zw.array_view());
	put_chunk(&out, "IEND", {});
	return out.array_view();
}

fn void? write_rgba(String path, int w, int h, char[] rgba)
{
	char[] data = encode_rgba(mem, w, h, rgba)!;
	defer free(data);
	File f = file::open(path, "wb")!;
	defer (void)f.close();
	f.write(data)!;
}
