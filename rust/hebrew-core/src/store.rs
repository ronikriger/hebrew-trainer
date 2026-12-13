//! Saving on the device. Mirrors `Store.swift` and writes the same two files, so the Rust engine
//! and the Swift one can open each other's saves:
//!
//! - `library.json`: your words and settings. List words are saved as progress only, and
//!   untouched ones not at all (`Library::compacted_for_saving`).
//! - `logs.jsonl`: every answer, one line each, appended and never rewritten.
//!
//! Files are replaced atomically: the new file is written next to the old one and renamed over
//! it, so a phone that dies mid-save keeps the old file, never half a new one.

use std::fs::{self, File, OpenOptions};
use std::io::{self, Write};
use std::path::{Path, PathBuf};
use std::time::{SystemTime, UNIX_EPOCH};

use crate::library::Library;
use crate::word::ReviewLog;

pub const FILE_NAME: &str = "library.json";
pub const LOGS_FILE_NAME: &str = "logs.jsonl";

/// What the logs file holds, so a save can append only the new answers.
#[derive(Clone, Debug, Default, PartialEq)]
struct LogsMark {
    count: usize,
    first: Option<f64>,
    last: Option<f64>,
}

/// Modification time and size of both files: if they change, another process wrote them.
#[derive(Clone, Debug, PartialEq)]
struct Stamp {
    main: Option<(SystemTime, u64)>,
    logs: Option<(SystemTime, u64)>,
}

/// Swift: `final class LibraryStore`. Swift guards it with a lock because widgets and the app
/// share it across threads; in Rust `&mut self` already makes every call exclusive, and you would
/// wrap the store in a `Mutex` to share it.
pub struct LibraryStore {
    pub path: PathBuf,
    pub logs_path: PathBuf,
    cached: Option<Library>,
    cached_stamp: Option<Stamp>,
    logs_on_disk: LogsMark,
}

impl LibraryStore {
    pub fn new(directory: impl AsRef<Path>) -> LibraryStore {
        let dir = directory.as_ref();
        let _ = fs::create_dir_all(dir);
        LibraryStore {
            path: dir.join(FILE_NAME),
            logs_path: dir.join(LOGS_FILE_NAME),
            cached: None,
            cached_stamp: None,
            logs_on_disk: LogsMark::default(),
        }
    }

    fn stamp(&self) -> Stamp {
        let of = |p: &Path| fs::metadata(p).ok().map(|m| (m.modified().unwrap_or(UNIX_EPOCH), m.len()));
        Stamp { main: of(&self.path), logs: of(&self.logs_path) }
    }

    // MARK: reading

    /// The library, with the 4,000 list words merged in. Read from disk only when the files
    /// changed since this store last read or wrote them.
    pub fn load(&mut self) -> &mut Library {
        let fresh = matches!((&self.cached, &self.cached_stamp), (Some(_), Some(st)) if *st == self.stamp());
        if !fresh {
            let lib = self.read_from_disk();
            self.cached = Some(lib);
            self.cached_stamp = Some(self.stamp());
        }
        self.cached.as_mut().expect("loaded above")
    }

    fn read_from_disk(&mut self) -> Library {
        let mut lib = match fs::read(&self.path) {
            Ok(data) => match serde_json::from_slice::<Library>(&data) {
                Ok(l) => l,
                Err(_) => {
                    // Never overwrite a file we can't read: keep a copy next to it first.
                    self.keep_unreadable_copy(&data);
                    Library::new()
                }
            },
            Err(_) => Library::new(),
        };
        if lib.logs.is_empty() {
            lib.logs = self.read_logs();
            self.logs_on_disk = mark_of(&lib.logs);
        } else {
            // An older save with the answers inside: they move to logs.jsonl on the next save.
            self.logs_on_disk = LogsMark::default();
        }
        lib.merge_word_list();
        lib
    }

    fn read_logs(&self) -> Vec<ReviewLog> {
        let Ok(data) = fs::read(&self.logs_path) else { return Vec::new() };
        let text = String::from_utf8_lossy(&data);
        // Each line on its own: a line cut short (the phone died mid-write) is skipped and the
        // rest still load. Swift joins the lines into one array first because one big decode is
        // faster there; serde reading line by line is already fast.
        text.lines().filter(|l| !l.trim().is_empty()).filter_map(|l| serde_json::from_str(l).ok()).collect()
    }

    fn keep_unreadable_copy(&self, data: &[u8]) {
        let secs = SystemTime::now().duration_since(UNIX_EPOCH).map(|d| d.as_secs()).unwrap_or(0);
        let copy = self.path.with_file_name(format!("library-unreadable-{secs}.json"));
        if !copy.exists() {
            let _ = write_atomically(&copy, data);
        }
    }

    /// Copies of save files that couldn't be read, newest first.
    pub fn unreadable_copies(&self) -> Vec<PathBuf> {
        let dir = self.path.parent().map(Path::to_path_buf).unwrap_or_default();
        let mut v: Vec<PathBuf> = fs::read_dir(dir)
            .map(|rd| rd.filter_map(|e| e.ok().map(|e| e.path())).collect())
            .unwrap_or_default();
        v.retain(|p| p.file_name().and_then(|n| n.to_str()).map(|n| n.starts_with("library-unreadable-")).unwrap_or(false));
        v.sort();
        v.reverse();
        v
    }

    // MARK: writing

    /// Load, change, save, as one step. Swift's version can also write on a background queue;
    /// here the caller decides (a thread, or `std::thread::spawn` with the store in a `Mutex`).
    pub fn update<R>(&mut self, change: impl FnOnce(&mut Library) -> R) -> io::Result<R> {
        let result = change(self.load());
        self.write_cached()?;
        Ok(result)
    }

    pub fn save(&mut self, mut library: Library) -> io::Result<()> {
        library.merge_word_list();
        self.cached = Some(library);
        self.write_cached()
    }

    fn write_cached(&mut self) -> io::Result<()> {
        let lib = self.cached.take().expect("write after load");
        let result = self.write(&lib);
        self.cached = Some(lib);
        result?;
        self.cached_stamp = Some(self.stamp());
        Ok(())
    }

    fn write(&mut self, library: &Library) -> io::Result<()> {
        // Answers first, so the words file never refers to answers that aren't on disk.
        self.write_logs(&library.logs)?;
        let main = library.compacted_for_saving();
        let data = serde_json::to_vec(&main).map_err(io::Error::other)?;
        write_atomically(&self.path, &data)
    }

    fn write_logs(&mut self, logs: &[ReviewLog]) -> io::Result<()> {
        let mark = &self.logs_on_disk;
        let can_append = mark.count > 0
            && mark.count <= logs.len()
            && logs.first().map(|l| l.date) == mark.first
            && Some(logs[mark.count - 1].date) == mark.last;
        if can_append && mark.count == logs.len() {
            return Ok(());
        }
        let new = if can_append { &logs[mark.count..] } else { logs };
        let mut data = Vec::with_capacity(new.len() * 64);
        for log in new {
            serde_json::to_writer(&mut data, log).map_err(io::Error::other)?;
            data.push(b'\n');
        }
        if can_append {
            let mut f = OpenOptions::new().append(true).open(&self.logs_path)?;
            f.write_all(&data)?;
        } else {
            write_atomically(&self.logs_path, &data)?;
        }
        self.logs_on_disk = mark_of(logs);
        Ok(())
    }

    // MARK: backups

    /// One file with everything, to keep or move to another phone.
    pub fn backup_data(library: &Library) -> serde_json::Result<Vec<u8>> {
        let mut lib = library.compacted_for_saving();
        lib.logs = library.logs.clone();
        serde_json::to_vec(&lib)
    }

    pub fn restore(data: &[u8]) -> serde_json::Result<Library> {
        let mut lib: Library = serde_json::from_slice(data)?;
        lib.merge_word_list();
        Ok(lib)
    }
}

fn mark_of(logs: &[ReviewLog]) -> LogsMark {
    LogsMark { count: logs.len(), first: logs.first().map(|l| l.date), last: logs.last().map(|l| l.date) }
}

/// Writes to a temporary file, flushes it to the disk, then renames it over the old one.
fn write_atomically(path: &Path, data: &[u8]) -> io::Result<()> {
    let tmp = path.with_extension("tmp");
    {
        let mut f = File::create(&tmp)?;
        f.write_all(data)?;
        f.sync_all()?;
    }
    fs::rename(&tmp, path)
}
