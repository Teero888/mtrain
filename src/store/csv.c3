// SPDX-License-Identifier: AGPL-3.0-only
// Copyright (C) 2026 Teero888
<*
 Append-only CSV logs (D22): one record per line, fields quoted when needed (RFC 4180 style), so user-chosen
 names containing commas or quotes survive. Appending a line at a time means a crash can at worst leave one
 incomplete last line, which the reader skips.
*>
module mtrain::store;
import std::collections::list, std::io;

<* Appends one field to out, quoted if it contains a comma, quote, CR or LF. *>
fn void csv_put_field(DString* out, String field)
{
	bool needs_quotes = false;
	foreach (c : field)
	{
		if (c == ',' || c == '"' || c == '\n' || c == '\r') needs_quotes = true;
	}
	if (!needs_quotes)
	{
		out.append(field);
		return;
	}
	out.append_char('"');
	foreach (c : field)
	{
		if (c == '"') out.append_char('"');
		out.append_char(c);
	}
	out.append_char('"');
}

<* Formats a record as one CSV line including the trailing newline (allocated). *>
fn String csv_line(Allocator allocator, String[] fields)
{
	DString out;
	out.init(allocator);
	foreach (i, f : fields)
	{
		if (i > 0) out.append_char(',');
		csv_put_field(&out, f);
	}
	out.append_char('\n');
	return out.str_view();
}

<* Parses CSV text into records (temp allocator). A record cut off by a crash (no closing newline) is dropped. *>
fn String[][] csv_parse_temp(String text)
{
	List{String[]} rows;
	rows.tinit();
	List{String} fields;
	fields.tinit();
	DString cur;
	cur.tinit();
	bool in_quotes = false;
	bool field_started = false;
	for (sz i = 0; i < text.len; i++)
	{
		char c = text[i];
		if (in_quotes)
		{
			if (c == '"')
			{
				if (i + 1 < text.len && text[i + 1] == '"')
				{
					cur.append_char('"');
					i++;
				}
				else
				{
					in_quotes = false;
				}
			}
			else
			{
				cur.append_char(c);
			}
			continue;
		}
		switch (c)
		{
			case '"':
				in_quotes = true;
				field_started = true;
			case ',':
				fields.push(cur.copy_str(tmem));
				cur.clear();
				field_started = true;
			case '\r':
				break;
			case '\n':
				fields.push(cur.copy_str(tmem));
				cur.clear();
				rows.push(fields.to_array(tmem));
				fields.clear();
				field_started = false;
			default:
				cur.append_char(c);
				field_started = true;
		}
	}
	// Anything after the last newline is an incomplete record (e.g. interrupted write): ignored.
	return rows.to_array(tmem);
}

<* Appends one record to a CSV file, writing the header first if the file is new or empty. *>
fn void? csv_append(String path, String[] header, String[] fields)
{
	@pool()
	{
		bool fresh = !file::is_file(path) || (file::get_size(path) ?? 0) == 0;
		File f = file::open(path, "ab")!;
		defer (void)f.close();
		if (fresh) f.write(csv_line(tmem, header))!;
		f.write(csv_line(tmem, fields))!;
	};
}
