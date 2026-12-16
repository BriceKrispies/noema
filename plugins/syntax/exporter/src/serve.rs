//! Framed in-memory parser for repository ingestion. The peer sends only a
//! grammar name and source bytes. No paths from the target are ever opened.
use super::{decode, export, plugin_by_name};
use std::io::{self, BufRead, Read, Write};

fn checked(grammar: &str, src: &[u8]) -> Result<Vec<u8>, String> {
    let plugin = plugin_by_name(grammar).ok_or("unknown grammar")?;
    let (tree, counts) = export(plugin, src)?;
    if counts.errors != 0 || counts.missing != 0 {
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
    Ok(tree)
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
        let (status, body) = match checked(grammar, &bytes) {
            Ok(tree) => ("ok", tree),
            Err(reason) => ("error", reason.into_bytes()),
        };
        writeln!(output, "{status} {}", body.len())?;
        output.write_all(&body)?;
        output.flush()?;
    }
}
