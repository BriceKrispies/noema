//! Placeholder engine for the server templates.
//!
//! `{{key}}` is HTML-escaped, `{{{key}}}` is inserted raw, and any other text is copied as written.
//! Unknown keys render as nothing. Written with tab indentation on purpose.

pub fn render(template: &str, lookup: &dyn Fn(&str) -> Option<String>) -> String {
	let mut out = String::with_capacity(template.len());
	let mut rest = template;
	while let Some(start) = rest.find("{{") {
		out.push_str(&rest[..start]);
		let after = &rest[start..];
		if after.starts_with("{{{") {
			if let Some(end) = after.find("}}}") {
				let key = after[3..end].trim();
				out.push_str(&lookup(key).unwrap_or_default());
				rest = &after[end + 3..];
				continue;
			}
		}
		match after[2..].find("}}") {
			Some(end) => {
				let key = after[2..2 + end].trim();
				out.push_str(&escape_html(&lookup(key).unwrap_or_default()));
				rest = &after[2 + end + 2..];
			}
			None => {
				out.push_str(after);
				rest = "";
			}
		}
	}
	out.push_str(rest);
	out
}

fn escape_html(text: &str) -> String {
	let mut escaped = String::with_capacity(text.len());
	for c in text.chars() {
		match c {
			'&' => escaped.push_str("&amp;"),
			'<' => escaped.push_str("&lt;"),
			'>' => escaped.push_str("&gt;"),
			'"' => escaped.push_str("&quot;"),
			'\'' => escaped.push_str("&#x27;"),
			other => escaped.push(other),
		}
	}
	escaped
}

#[cfg(test)]
mod tests {
	use super::render;

	#[test]
	fn escapes_double_braces_and_keeps_triple() {
		let out = render("<t>{{a}}</t>{{{b}}}", &|k| Some(format!("<{k}>")));
		assert_eq!(out, "<t>&lt;a&gt;</t><b>");
	}
}
