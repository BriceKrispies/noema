//! Ordered, bounded input pipeline for every grammar. Only the consumer parses,
//! records refusals and emits bytes. A rendezvous bounds read-ahead to one
//! prefix per reader, including when the first file is very slow or very large.
use crate::tel;
use std::{
    fs::{self, File},
    io::{self, Read},
    path::PathBuf,
    sync::mpsc::sync_channel,
    thread,
};

const READERS: usize = 2;
const PREFIX: u64 = 4 * 1024 * 1024;

fn prefix(path: &PathBuf) -> io::Result<(Vec<u8>, Option<File>)> {
    let mut file = File::open(path)?;
    let mut bytes = Vec::new();
    let n = file.by_ref().take(PREFIX).read_to_end(&mut bytes)?;
    Ok((bytes, (n as u64 == PREFIX).then_some(file)))
}

pub fn ordered(paths: &[(String, PathBuf)], mut consume: impl FnMut(&str, Vec<u8>)) {
    if paths.len() < READERS || std::env::var("NOEMA_INPUTS").as_deref() == Ok("off") {
        for (name, path) in paths {
            let bytes =
                tel::reader(1, name, || fs::read(path)).unwrap_or_else(|e| panic!("{name}: {e}"));
            consume(name, bytes);
        }
        return;
    }
    thread::scope(|scope| {
        let mut lanes = Vec::new();
        for lane in 0..READERS {
            let (send, receive) = sync_channel(0);
            lanes.push(receive);
            scope.spawn(move || {
                for (name, path) in paths.iter().skip(lane).step_by(READERS) {
                    let input = tel::reader(lane + 2, name, || prefix(path));
                    if send.send(input).is_err() {
                        break;
                    }
                }
            });
        }
        for (i, (name, _)) in paths.iter().enumerate() {
            let (mut bytes, tail) = tel::stage_quiet("wait.input", || {
                lanes[i % READERS].recv().expect("input reader")
            })
            .unwrap_or_else(|e| panic!("{name}: {e}"));
            if let Some(mut file) = tail {
                // Continue on the same handle. Never reopen or truncate large files.
                tel::reader(1, name, || file.read_to_end(&mut bytes))
                    .unwrap_or_else(|e| panic!("{name}: {e}"));
            }
            consume(name, bytes);
        }
    });
}
