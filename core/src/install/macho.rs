// Editing the load commands of an app's executables and libraries: which libraries they
// load, where they look for them, and which SDK they say they were built with. Only the
// headers are read and written, so a large executable doesn't have to fit in memory.

use std::fs::{File, OpenOptions};
use std::io::{Read, Seek, SeekFrom, Write};
use std::path::Path;

const MH_MAGIC_64: u32 = 0xfeed_facf;
const FAT_MAGIC: u32 = 0xcafe_babe;
const CPU_ARM64: u32 = 0x0100_000c;
const HEADER: usize = 32;

const LC_SEGMENT_64: u32 = 0x19;
const LC_LOAD_DYLIB: u32 = 0xc;
const LC_ID_DYLIB: u32 = 0xd;
const LC_LOAD_WEAK_DYLIB: u32 = 0x8000_0018;
const LC_REEXPORT_DYLIB: u32 = 0x8000_001f;
const LC_LOAD_UPWARD_DYLIB: u32 = 0x8000_0023;
const LC_LAZY_LOAD_DYLIB: u32 = 0x20;
const LC_RPATH: u32 = 0x8000_001c;
const LC_CODE_SIGNATURE: u32 = 0x1d;
const LC_VERSION_MIN_IPHONEOS: u32 = 0x25;
const LC_BUILD_VERSION: u32 = 0x32;
const LC_ENCRYPTION_INFO_64: u32 = 0x2c;

/// Where a removed library points instead. Taking its command out would renumber the
/// libraries after it, and the app would look for their symbols in the wrong ones.
const NOWHERE: &str = "@loader_path/-";

const SHORT: &str = "is cut short";

#[derive(Clone)]
struct Command(Vec<u8>);

impl Command {
    fn u32(&self, at: usize) -> u32 {
        self.0.get(at..at + 4).map_or(0, |b| u32::from_le_bytes(b.try_into().unwrap()))
    }

    fn set(&mut self, at: usize, value: u32) {
        if let Some(b) = self.0.get_mut(at..at + 4) {
            b.copy_from_slice(&value.to_le_bytes());
        }
    }

    fn kind(&self) -> u32 {
        self.u32(0)
    }

    fn loads(&self) -> bool {
        matches!(
            self.kind(),
            LC_LOAD_DYLIB | LC_LOAD_WEAK_DYLIB | LC_REEXPORT_DYLIB | LC_LOAD_UPWARD_DYLIB | LC_LAZY_LOAD_DYLIB
        )
    }

    /// The text a library or rpath command ends with.
    fn text(&self) -> String {
        let name = self.0.get(self.u32(8) as usize..).unwrap_or_default();
        let end = name.iter().position(|b| *b == 0).unwrap_or(name.len());
        String::from_utf8_lossy(&name[..end]).into_owned()
    }

    fn set_text(&mut self, text: &str) {
        let at = self.u32(8) as usize;
        self.0.truncate(at);
        self.0.extend(text.as_bytes());
        self.0.resize((at + text.len() + 1).next_multiple_of(8), 0);
        self.set(4, self.0.len() as u32);
    }

    fn library(path: &str, weak: bool) -> Self {
        let mut data = Vec::new();
        // cmd, cmdsize, name offset, timestamp, current and compatibility version.
        for value in [if weak { LC_LOAD_WEAK_DYLIB } else { LC_LOAD_DYLIB }, 24, 24, 2, 0x10000, 0x10000] {
            data.extend(value.to_le_bytes());
        }
        let mut command = Self(data);
        command.set_text(path);
        command
    }

    fn rpath(path: &str) -> Self {
        let mut data = Vec::new();
        for value in [LC_RPATH, 12, 12] {
            data.extend(value.to_le_bytes());
        }
        let mut command = Self(data);
        command.set_text(path);
        command
    }
}

struct Slice {
    at: u64,
    filetype: u32,
    subtype: u32,
    commands: Vec<Command>,
    /// How far the commands can grow: up to where the first section's contents start.
    room: usize,
    size: usize,
}

fn be(data: &[u8], at: usize) -> u32 {
    data.get(at..at + 4).map_or(0, |b| u32::from_be_bytes(b.try_into().unwrap()))
}

fn le(data: &[u8], at: usize) -> u32 {
    data.get(at..at + 4).map_or(0, |b| u32::from_le_bytes(b.try_into().unwrap()))
}

/// (cpu, subtype, offset, size) of every slice in a universal file, or nothing for a plain one.
fn fat_slices(head: &[u8]) -> Vec<(u32, u32, u64, u64)> {
    if be(head, 0) != FAT_MAGIC {
        return Vec::new();
    }
    (0..be(head, 4).min(16) as usize)
        .map(|i| 8 + i * 20)
        .map(|a| (be(head, a), be(head, a + 4) & 0xff_ffff, be(head, a + 8).into(), be(head, a + 12).into()))
        .collect()
}

fn parse(header: &[u8], body: &[u8], at: u64) -> Result<Slice, String> {
    let mut commands = Vec::new();
    let mut room = usize::MAX;
    let mut pos = 0;
    for _ in 0..le(header, 16) {
        let length = le(body, pos + 4) as usize;
        let data = body.get(pos..pos + length).filter(|d| d.len() >= 8).ok_or("is damaged")?;
        let command = Command(data.to_vec());
        if command.kind() == LC_SEGMENT_64 {
            for i in 0..command.u32(64) as usize {
                let offset = command.u32(72 + i * 80 + 48) as usize;
                if offset > 0 {
                    room = room.min(offset);
                }
            }
        }
        commands.push(command);
        pos += length;
    }
    Ok(Slice { at, filetype: le(header, 12), subtype: le(header, 8) & 0xff_ffff, commands, room, size: body.len() })
}

/// The 64-bit ARM slices of a file. `what` names it in errors.
fn slices(file: &mut File, what: &str) -> Result<Vec<Slice>, String> {
    let fail = |why: &str| format!("{what} {why}.");
    let length = file.metadata().map_err(|e| format!("{what}: {e}"))?.len();
    let mut head = vec![0; 4096.min(length as usize)];
    file.seek(SeekFrom::Start(0)).and_then(|_| file.read_exact(&mut head)).map_err(|_| fail(SHORT))?;
    let fat = fat_slices(&head);
    let starts: Vec<u64> = match be(&head, 0) == FAT_MAGIC {
        true => fat.iter().filter(|s| s.0 == CPU_ARM64).map(|s| s.2).collect(),
        false => vec![0],
    };
    let mut found = Vec::new();
    for at in starts {
        let mut header = [0; HEADER];
        file.seek(SeekFrom::Start(at)).and_then(|_| file.read_exact(&mut header)).map_err(|_| fail(SHORT))?;
        if le(&header, 0) != MH_MAGIC_64 || le(&header, 4) != CPU_ARM64 {
            return Err(fail("isn't a 64-bit ARM file"));
        }
        let size = le(&header, 20) as u64;
        if at + HEADER as u64 + size > length {
            return Err(fail(SHORT));
        }
        let mut body = vec![0; size as usize];
        file.read_exact(&mut body).map_err(|_| fail(SHORT))?;
        found.push(parse(&header, &body, at).map_err(|e| fail(&e))?);
    }
    if found.is_empty() {
        return Err(fail("has no 64-bit ARM version"));
    }
    Ok(found)
}

fn name_of(path: &Path) -> String {
    path.file_name().map(|n| n.to_string_lossy().into_owned()).unwrap_or_default()
}

/// Changes the commands of every slice with `change`, which says whether it did.
fn edit(path: &Path, mut change: impl FnMut(&mut Vec<Command>) -> bool) -> Result<bool, String> {
    let what = name_of(path);
    let mut file = OpenOptions::new().read(true).write(true).open(path).map_err(|e| format!("{what}: {e}"))?;
    let mut changed = false;
    let mut writes = Vec::new();
    for mut slice in slices(&mut file, &what)? {
        if !change(&mut slice.commands) {
            continue;
        }
        let mut data: Vec<u8> = slice.commands.iter().flat_map(|c| c.0.iter().copied()).collect();
        let length = data.len();
        if length > slice.size {
            let mut spare = vec![0; length - slice.size];
            let fits = HEADER + length <= slice.room
                && file.seek(SeekFrom::Start(slice.at + (HEADER + slice.size) as u64)).is_ok()
                && file.read_exact(&mut spare).is_ok()
                && spare.iter().all(|b| *b == 0);
            if !fits {
                return Err(format!("{what} has no room for this many more libraries. Use fewer tweaks, or shorter file names."));
            }
        }
        data.resize(length.max(slice.size), 0);
        writes.push((slice.at, slice.commands.len() as u32, length as u32, data));
        changed = true;
    }
    for (at, count, length, data) in writes {
        let mut counts = count.to_le_bytes().to_vec();
        counts.extend(length.to_le_bytes());
        file.seek(SeekFrom::Start(at + 16))
            .and_then(|_| file.write_all(&counts))
            .and_then(|_| file.seek(SeekFrom::Start(at + HEADER as u64)))
            .and_then(|_| file.write_all(&data))
            .map_err(|e| format!("{what}: {e}"))?;
    }
    Ok(changed)
}

/// Makes `path` load `library`, and look in `rpath` for it when one is given.
pub(super) fn add_library(path: &Path, library: &str, weak: bool, rpath: Option<&str>) -> Result<bool, String> {
    edit(path, |commands| {
        let mut changed = false;
        if let Some(rpath) = rpath {
            if !commands.iter().any(|c| c.kind() == LC_RPATH && c.text() == rpath) {
                commands.push(Command::rpath(rpath));
                changed = true;
            }
        }
        if !commands.iter().any(|c| c.loads() && c.text() == library) {
            commands.push(Command::library(library, weak));
            changed = true;
        }
        changed
    })
}

/// Stops `path` from loading these libraries.
pub(super) fn drop_libraries(path: &Path, libraries: &[String]) -> Result<bool, String> {
    edit(path, |commands| {
        let mut changed = false;
        for command in commands.iter_mut().filter(|c| c.loads() && libraries.contains(&c.text())) {
            command.set(0, LC_LOAD_WEAK_DYLIB);
            command.set_text(NOWHERE);
            changed = true;
        }
        changed
    })
}

/// Points the libraries `path` loads somewhere else, when `new_path` gives a place.
pub(super) fn redirect_libraries(path: &Path, new_path: impl Fn(&str) -> Option<String>) -> Result<bool, String> {
    edit(path, |commands| {
        let mut changed = false;
        for command in commands.iter_mut().filter(|c| c.loads()) {
            let old = command.text();
            if let Some(new) = new_path(&old).filter(|new| *new != old) {
                command.set_text(&new);
                changed = true;
            }
        }
        changed
    })
}

/// Rewrites the SDK version an app says it was built with. iOS picks the design it
/// gives an app by this. `change` gets the version, such as 0x1a0000 for 26.0.
pub(super) fn change_sdk(path: &Path, change: impl Fn(u32) -> u32) -> Result<bool, String> {
    edit(path, |commands| {
        let mut changed = false;
        for command in commands.iter_mut() {
            let at = match command.kind() {
                LC_BUILD_VERSION => 16,
                LC_VERSION_MIN_IPHONEOS => 12,
                _ => continue,
            };
            let (old, new) = (command.u32(at), change(command.u32(at)));
            if old != new {
                command.set(at, new);
                changed = true;
            }
        }
        changed
    })
}

#[derive(Default, Debug)]
pub(super) struct Facts {
    pub(super) libraries: Vec<String>,
    /// Still encrypted by the App Store, so it can't run once it's signed again.
    pub(super) encrypted: bool,
    pub(super) is_library: bool,
    /// Only has the arm64e version that system processes use.
    pub(super) arm64e_only: bool,
    /// LC_BUILD_VERSION's platform: 2 is iOS. None for older files.
    pub(super) platform: Option<u32>,
}

fn facts_of(slices: &[Slice]) -> Facts {
    let mut facts = Facts { arm64e_only: slices.iter().all(|s| s.subtype & 0xff == 2), ..Default::default() };
    for slice in slices {
        facts.is_library |= slice.filetype == 6;
        for command in &slice.commands {
            match command.kind() {
                LC_ENCRYPTION_INFO_64 => facts.encrypted |= command.u32(16) != 0,
                LC_BUILD_VERSION => facts.platform = Some(command.u32(8)),
                _ if command.loads() => {
                    let text = command.text();
                    if text != NOWHERE && !facts.libraries.contains(&text) {
                        facts.libraries.push(text);
                    }
                }
                _ => {}
            }
        }
    }
    facts
}

pub(super) fn facts(path: &Path) -> Result<Facts, String> {
    let what = name_of(path);
    let mut file = File::open(path).map_err(|e| format!("{what}: {e}"))?;
    Ok(facts_of(&slices(&mut file, &what)?))
}

/// The same from a stream, for a file that's still inside an IPA. None if it can't be read.
pub(super) fn facts_from(mut stream: impl Read) -> Option<Facts> {
    let mut data = vec![0; 4096];
    stream.read_exact(&mut data).ok()?;
    let start = match be(&data, 0) == FAT_MAGIC {
        true => fat_slices(&data).iter().find(|s| s.0 == CPU_ARM64)?.2,
        false => 0,
    };
    if start > 0 {
        std::io::copy(&mut (&mut stream).take(start.checked_sub(4096)?), &mut std::io::sink()).ok()?;
        stream.read_exact(&mut data).ok()?;
    }
    if le(&data, 0) != MH_MAGIC_64 {
        return None;
    }
    let total = HEADER + (le(&data, 20) as usize).min(4 << 20);
    if total > data.len() {
        let have = data.len();
        data.resize(total, 0);
        stream.read_exact(&mut data[have..]).ok()?;
    }
    let slice = parse(&data[..HEADER], &data[HEADER..total], 0).ok()?;
    Some(facts_of(&[slice]))
}

/// Leaves only the plain arm64 version in a universal library. Older tweaks carry an
/// arm64e one that newer iOS versions refuse to load. Nothing to do for other files.
pub(super) fn keep_arm64(path: &Path) -> Result<(), String> {
    let what = name_of(path);
    let data = std::fs::read(path).map_err(|e| format!("{what}: {e}"))?;
    if let Some((_, _, at, size)) = fat_slices(&data).into_iter().find(|s| s.0 == CPU_ARM64 && s.1 & 0xff != 2) {
        let slice = data.get(at as usize..(at + size) as usize).ok_or(format!("{what} {SHORT}."))?;
        std::fs::write(path, slice).map_err(|e| format!("{what}: {e}"))?;
    }
    Ok(())
}

/// The entitlements a signed executable carries.
pub(super) fn entitlements(path: &Path) -> Option<plist::Dictionary> {
    let mut file = File::open(path).ok()?;
    let found = slices(&mut file, "").ok()?;
    let slice = found.first()?;
    let command = slice.commands.iter().find(|c| c.kind() == LC_CODE_SIGNATURE)?;
    let mut data = vec![0; command.u32(12) as usize];
    file.seek(SeekFrom::Start(slice.at + u64::from(command.u32(8)))).ok()?;
    file.read_exact(&mut data).ok()?;
    (0..be(&data, 8) as usize).find_map(|i| {
        let at = be(&data, 12 + i * 8 + 4) as usize;
        if be(&data, at) != 0xfade_7171 {
            return None;
        }
        plist::from_bytes(data.get(at + 8..at + be(&data, at + 4) as usize)?).ok()
    })
}

#[cfg(test)]
mod tests {
    use super::*;

    /// An arm64 file whose first section starts at `text`, loading two libraries.
    fn sample(text: u32) -> Vec<u8> {
        let mut segment = Command(vec![0; 152]);
        segment.set(0, LC_SEGMENT_64);
        segment.set(4, 152);
        segment.set(64, 1);
        segment.set(72 + 48, text);
        let mut version = Command(vec![0; 24]);
        for (at, v) in [(0, LC_BUILD_VERSION), (4, 24), (8, 2), (12, 0x0f0000), (16, 0x110000)] {
            version.set(at, v);
        }
        let commands = [segment, version, Command::library("/usr/lib/libA.dylib", false), Command::library("/usr/lib/libB.dylib", false)];
        let body: Vec<u8> = commands.iter().flat_map(|c| c.0.clone()).collect();
        let mut d = Vec::new();
        for v in [MH_MAGIC_64, CPU_ARM64, 0, 2, 4, body.len() as u32, 0, 0] {
            d.extend(v.to_le_bytes());
        }
        d.extend(body);
        d.resize(8192, 0);
        d
    }

    fn on_disk(name: &str, data: &[u8]) -> std::path::PathBuf {
        let path = std::env::temp_dir().join(format!("altload-macho-{}-{name}", std::process::id()));
        std::fs::write(&path, data).unwrap();
        path
    }

    #[test]
    fn libraries_are_added_once_and_removed_without_renumbering() {
        let path = on_disk("add", &sample(4096));
        assert!(add_library(&path, "@rpath/T.dylib", true, Some("@executable_path/Frameworks")).unwrap());
        assert!(!add_library(&path, "@rpath/T.dylib", true, Some("@executable_path/Frameworks")).unwrap());
        assert_eq!(facts(&path).unwrap().libraries, ["/usr/lib/libA.dylib", "/usr/lib/libB.dylib", "@rpath/T.dylib"]);

        assert!(drop_libraries(&path, &["/usr/lib/libA.dylib".into()]).unwrap());
        let mut file = File::open(&path).unwrap();
        let loads: Vec<String> = slices(&mut file, "").unwrap()[0].commands.iter().filter(|c| c.loads()).map(Command::text).collect();
        assert_eq!(loads, [NOWHERE, "/usr/lib/libB.dylib", "@rpath/T.dylib"]);
        assert_eq!(std::fs::metadata(&path).unwrap().len(), 8192);
        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn a_full_header_is_left_alone() {
        let data = sample(32 + 152 + 24 + 48 * 2);
        let path = on_disk("full", &data);
        assert!(add_library(&path, "@rpath/T.dylib", true, None).is_err());
        assert_eq!(std::fs::read(&path).unwrap(), data);
        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn the_sdk_changes_and_the_universal_file_is_thinned() {
        let plain = sample(4096);
        let mut fat = Vec::new();
        for v in [FAT_MAGIC, 2, CPU_ARM64, 2, 4096, 8192, 12, CPU_ARM64, 0, 12288, 8192, 12] {
            fat.extend(v.to_be_bytes());
        }
        fat.resize(4096, 0);
        fat.extend(&plain);
        fat.extend(&plain);
        let path = on_disk("fat", &fat);
        assert!(change_sdk(&path, |v| v.max(0x1a0000)).unwrap());
        assert_eq!(facts_from(File::open(&path).unwrap()).unwrap().platform, Some(2));
        keep_arm64(&path).unwrap();
        let thin = std::fs::read(&path).unwrap();
        assert_eq!(thin.len(), 8192);
        assert_eq!(le(&thin, 32 + 152 + 16), 0x1a0000);
        let _ = std::fs::remove_file(path);
    }

    #[test]
    fn damaged_files_are_refused() {
        for data in [vec![], vec![0; 64], sample(4096)[..100].to_vec()] {
            let path = on_disk("bad", &data);
            assert!(facts(&path).is_err());
            assert!(facts_from(&data[..]).is_none());
            let _ = std::fs::remove_file(path);
        }
    }
}
