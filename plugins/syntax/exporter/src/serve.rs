//! Framed in-memory parser for repository ingestion. The peer sends only a
//! grammar name and source bytes. No paths from the target are ever opened.
use super::{decode, description, export, kind_table, plugin_by_name, put_num, Counts, PLUGINS};
use pulldown_cmark::{Alignment, CodeBlockKind, Event, LinkType, Options, Parser, Tag};
use std::io::{self, BufRead, Read, Write};

enum Goal {
    Source,
    Archive,
}

fn reproduce(grammar: &str, src: &[u8], goal: Goal) -> Result<(Vec<u8>, Counts), String> {
    let plugin = plugin_by_name(grammar).ok_or("unknown grammar")?;
    let (tree, counts) = export(plugin, src)?;
    if matches!(goal, Goal::Source) && (counts.errors != 0 || counts.missing != 0) {
        return Err(format!(
            "{} ERROR, {} MISSING nodes",
            counts.errors, counts.missing
        ));
    }
    // The exporter can describe an unknown site in a host. The repository
    // contract requires a grammar for every embedded language.
    let unknown = counts
        .listing
        .iter()
        .filter(|s| s.starts_with("UNKNOWN "))
        .map(String::as_str)
        .collect::<Vec<_>>()
        .join("\n");
    if !unknown.is_empty() {
        return Err(unknown);
    }
    let written = decode(&tree)?;
    if written.text != src || written.grammar != grammar || written.pin != plugin.crate_pin {
        return Err("writer or grammar mismatch".into());
    }
    if export(plugin, &written.text)?.0 != tree {
        return Err("parser readback changed the tree".into());
    }
    Ok((tree, counts))
}

fn checked(grammar: &str, src: &[u8]) -> Result<Vec<u8>, String> {
    Ok(reproduce(grammar, src, Goal::Source)?.0)
}

/// CommonMark with tables. An event refers to its own half-open UTF-8
/// byte span, not the length of the Unicode payload after entity expansion.
/// The contents of a link or image are its child events. Effective link
/// destinations and titles come from the reference parser's resolution.
fn document(src: &[u8]) -> Result<Vec<u8>, String> {
    let text = std::str::from_utf8(src).map_err(|e| format!("invalid UTF-8 Markdown: {e}"))?;
    let mut out = vec![b'['];
    let mut stack = Vec::new();
    let parser = Parser::new_ext(text, Options::ENABLE_TABLES);
    for (event, range) in parser.into_offset_iter() {
        let (lo, hi) = (range.start, range.end);
        if text.get(range).is_none() {
            return Err(format!("invalid CommonMark span {lo}..{hi}"));
        }
        if out.len() > 1 {
            out.push(b',');
        }
        let mut emit = |kind: &str, content: &str, extra: &str| {
            serde_json::to_writer(&mut out, &(kind, lo, hi, content, extra))
                .map_err(|e| format!("cannot encode Markdown event: {e}"))
        };
        match event {
            Event::Start(tag) => {
                let end = tag.to_end();
                let mut open = |name: &'static str, content: &str, extra: &str| {
                    stack.push((end, name));
                    emit(&format!("start:{name}"), content, extra)
                };
                match tag {
                    Tag::Paragraph => open("paragraph", "", "")?,
                    Tag::Heading { level, .. } => open("heading", &(level as u8).to_string(), "")?,
                    Tag::BlockQuote(None) => open("block_quote", "", "")?,
                    Tag::CodeBlock(CodeBlockKind::Fenced(info)) => {
                        open("code_block", &info, "fenced")?
                    }
                    Tag::CodeBlock(CodeBlockKind::Indented) => open("code_block", "", "indented")?,
                    Tag::HtmlBlock => open("html_block", "", "")?,
                    Tag::List(start) => open(
                        "list",
                        &start.map(|n| n.to_string()).unwrap_or_default(),
                        "",
                    )?,
                    Tag::Item => open("item", "", "")?,
                    Tag::Table(columns) => {
                        let alignments = columns
                            .iter()
                            .map(|a| match a {
                                Alignment::None => "none",
                                Alignment::Left => "left",
                                Alignment::Center => "center",
                                Alignment::Right => "right",
                            })
                            .collect::<Vec<_>>()
                            .join(",");
                        open("table", &alignments, "")?;
                    }
                    Tag::TableHead => open("table_head", "", "")?,
                    Tag::TableRow => open("table_row", "", "")?,
                    Tag::TableCell => open("table_cell", "", "")?,
                    Tag::Emphasis => open("emphasis", "", "")?,
                    Tag::Strong => open("strong", "", "")?,
                    Tag::Link {
                        dest_url,
                        title,
                        link_type,
                        ..
                    } => {
                        if link_type == LinkType::Email {
                            open("link", &format!("mailto:{dest_url}"), &title)?;
                        } else {
                            open("link", &dest_url, &title)?;
                        }
                    }
                    Tag::Image {
                        dest_url, title, ..
                    } => open("image", &dest_url, &title)?,
                    _ => return Err(format!("unsupported Markdown container at {lo}..{hi}")),
                }
            }
            Event::End(end) => {
                let Some((expected, name)) = stack.pop() else {
                    return Err(format!("unmatched Markdown end at {lo}..{hi}"));
                };
                if end != expected {
                    return Err(format!("wrong Markdown end at {lo}..{hi}"));
                }
                emit(&format!("end:{name}"), "", "")?;
            }
            Event::Text(s) => emit("text", &s, "")?,
            Event::Code(s) => emit("code", &s, "")?,
            Event::Html(s) => emit("html", &s, "")?,
            Event::InlineHtml(s) => emit("inline_html", &s, "")?,
            Event::SoftBreak => emit("soft_break", "", "")?,
            Event::HardBreak => emit("hard_break", "", "")?,
            Event::Rule => emit("rule", "", "")?,
            _ => return Err(format!("unsupported Markdown event at {lo}..{hi}")),
        }
    }
    if !stack.is_empty() {
        return Err("unclosed Markdown container".into());
    }
    out.push(b']');
    Ok(out)
}

fn request(grammar: &str, src: &[u8]) -> Result<Vec<u8>, String> {
    // These operations describe *data produced by the parser*. A recovered
    // tree may be a faithful archive even though checked() refuses its source.
    if let Some(name) = grammar.strip_prefix("archive:") {
        let (tree, counts) = reproduce(name, src, Goal::Archive)?;
        let mut result = Vec::new();
        put_num(&mut result, counts.errors);
        put_num(&mut result, counts.missing);
        result.extend(tree);
        return Ok(result);
    }
    if let Some(name) = grammar.strip_prefix("describe:") {
        let p = plugin_by_name(name).ok_or("unknown grammar")?;
        return Ok(description(p).into_bytes());
    }
    if grammar == "identify-kinds" {
        let mut matching = PLUGINS.iter().filter(|p| kind_table(p).as_bytes() == src);
        let p = matching.next().ok_or("no matching grammar kind table")?;
        if matching.next().is_some() {
            return Err("ambiguous grammar kind table".into());
        }
        return Ok(description(p).into_bytes());
    }
    if grammar != "markdown-document" {
        return checked(grammar, src);
    }
    // Refuse the entire host if any embedded language lacks checked syntax.
    // A successful document parse makes no claim about code block behavior.
    let tree = checked("markdown", src)?;
    let events = document(src)?;
    let written = decode(&tree)?;
    if document(&written.text)? != events {
        return Err("Markdown document changed after NSYN reconstruction".into());
    }
    Ok(events)
}

pub fn run() -> io::Result<()> {
    let mut input = io::stdin().lock();
    let mut output = io::stdout().lock();
    loop {
        let mut header = String::new();
        if input.by_ref().take(256).read_line(&mut header)? == 0 {
            return Ok(());
        }
        let invalid = || io::Error::new(io::ErrorKind::InvalidData, "invalid NSYN request");
        let line = header.strip_suffix('\n').ok_or_else(invalid)?;
        let (grammar, size) = line.trim_end().split_once(' ').ok_or_else(invalid)?;
        let len = size.parse::<usize>().map_err(|_| invalid())?;
        let mut bytes = Vec::new();
        input.by_ref().take(len as u64).read_to_end(&mut bytes)?;
        if bytes.len() != len {
            return Err(invalid());
        }
        let (status, body) = match request(grammar, &bytes) {
            Ok(tree) => ("ok", tree),
            Err(reason) => ("error", reason.into_bytes()),
        };
        writeln!(output, "{status} {}", body.len())?;
        output.write_all(&body)?;
        output.flush()?;
    }
}
