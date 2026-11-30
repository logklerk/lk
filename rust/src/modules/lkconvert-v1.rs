use std::collections::BTreeMap;
use std::env;
use std::fs::{self, File};
use std::io::{self, BufRead, BufReader, BufWriter, Read, Write};
use std::path::{Path, PathBuf};
use std::sync::atomic::{AtomicUsize, Ordering};
use std::thread;

const BIN_MAGIC: &[u8; 6] = b"LKBIN\x01";

#[derive(Clone, Copy, PartialEq, Eq)]
enum Fmt { Md, Csv, Tsv, Bin }

impl Fmt {
    fn from_str(s: &str) -> Option<Self> {
        match s.to_ascii_lowercase().as_str() {
            "md" | "md-classic" => Some(Fmt::Md),
            "csv" => Some(Fmt::Csv),
            "tsv" => Some(Fmt::Tsv),
            "bin" => Some(Fmt::Bin),
            _ => None,
        }
    }
    fn ext(self) -> &'static str {
        match self { Fmt::Md => "md", Fmt::Csv => "csv", Fmt::Tsv => "tsv", Fmt::Bin => "bin" }
    }
}

#[derive(Clone, Copy, PartialEq, Eq)]
enum Collision { No, Yes, Compare }

impl Collision {
    fn from_str(s: &str) -> Option<Self> {
        match s.to_ascii_lowercase().as_str() {
            "no" => Some(Collision::No),
            "yes" => Some(Collision::Yes),
            "compare" => Some(Collision::Compare),
            _ => None,
        }
    }
}

#[derive(Clone)]
struct Entry {
    hh: u8, mm: u8, ss: u8,
    tag: String,
    payload: String,
}

struct Doc {
    date: String, // YYYY-MM-DD
    day_summary: String,
    created: String, // HH:MM:SS
    hours: BTreeMap<u8, (String, Vec<Entry>)>, // hour -> (hourly_summary, entries)
}

// Bit-pack YYYY(12) MM(4) DD(5) hh(5) mm(6) ss(6) into u64
fn pack_ts(y: u16, m: u8, d: u8, hh: u8, mm: u8, ss: u8) -> u64 {
    ((y as u64 & 0xFFF) << 26)
        | ((m as u64 & 0xF) << 22)
        | ((d as u64 & 0x1F) << 17)
        | ((hh as u64 & 0x1F) << 12)
        | ((mm as u64 & 0x3F) << 6)
        | (ss as u64 & 0x3F)
}

fn unpack_ts(v: u64) -> (u16, u8, u8, u8, u8, u8) {
    let y = ((v >> 26) & 0xFFF) as u16;
    let m = ((v >> 22) & 0xF) as u8;
    let d = ((v >> 17) & 0x1F) as u8;
    let hh = ((v >> 12) & 0x1F) as u8;
    let mm = ((v >> 6) & 0x3F) as u8;
    let ss = (v & 0x3F) as u8;
    (y, m, d, hh, mm, ss)
}

fn parse_hms(s: &str) -> Option<(u8, u8, u8)> {
    let p: Vec<&str> = s.trim().split(':').collect();
    if p.len() != 3 { return None; }
    Some((p[0].parse().ok()?, p[1].parse().ok()?, p[2].parse().ok()?))
}

fn parse_ymd(s: &str) -> (u16, u8, u8) {
    let p: Vec<&str> = s.split('-').collect();
    if p.len() == 3 {
        if let (Ok(y), Ok(m), Ok(d)) = (p[0].parse(), p[1].parse(), p[2].parse()) {
            return (y, m, d);
        }
    }
    (1970, 1, 1)
}

fn read_md(path: &Path) -> io::Result<Doc> {
    let f = File::open(path)?;
    let reader = BufReader::new(f);
    let mut doc = Doc {
        date: path.file_stem().and_then(|s| s.to_str()).unwrap_or("1970-01-01").to_string(),
        day_summary: String::new(),
        created: "00:00:00".to_string(),
        hours: BTreeMap::new(),
    };
    let mut cur_hour: u8 = 0;

    for line in reader.lines() {
        let l = line?;
        let t = l.trim_start();
        if let Some(rest) = t.strip_prefix("- # [[") {
            if let Some(end) = rest.find("]]") {
                doc.date = rest[..end].to_string();
                if let Some(s) = rest[end + 2..].strip_prefix(" - ") {
                    doc.day_summary = s.trim().to_string();
                }
            }
        } else if let Some(rest) = t.strip_prefix("created: [[") {
            if let Some(idx) = rest.find("]] - ") {
                doc.created = rest[idx + 5..].trim().to_string();
            }
        } else if let Some(rest) = t.strip_prefix("- ## ") {
            if rest.len() >= 2 {
                if let Ok(h) = rest[..2].parse::<u8>() {
                    cur_hour = h;
                    let sum = rest.find(" - ").map(|i| rest[i + 3..].trim().to_string()).unwrap_or_default();
                    doc.hours.entry(cur_hour).or_insert((sum, Vec::new()));
                }
            }
        } else if let Some(rest) = t.strip_prefix("- ") {
            if rest.len() >= 11 && &rest[8..11] == " - " {
                if let Some((hh, mm, ss)) = parse_hms(&rest[..8]) {
                    let body = &rest[11..];
                    let (tag, payload) = if let Some(r) = body.strip_prefix("[[") {
                        if let Some(i) = r.find("]] >> ") {
                            (r[..i].to_string(), r[i + 6..].to_string())
                        } else { (String::new(), body.to_string()) }
                    } else { (String::new(), body.to_string()) };
                    doc.hours.entry(cur_hour).or_insert(("Hourly Summary".into(), Vec::new()))
                        .1.push(Entry { hh, mm, ss, tag, payload });
                }
            }
        }
    }
    Ok(doc)
}

fn write_md(doc: &Doc, out: &mut dyn Write) -> io::Result<()> {
    if doc.day_summary.is_empty() {
        writeln!(out, "- # [[{}]]", doc.date)?;
    } else {
        writeln!(out, "- # [[{}]] - {}", doc.date, doc.day_summary)?;
    }
    writeln!(out, "    created: [[{}]] - {}", doc.date, doc.created)?;
    for (h, (sum, entries)) in &doc.hours {
        let s = if sum.is_empty() { "(Hourly Summary)" } else { sum.as_str() };
        writeln!(out, "    - ## {:02}:00 - {}", h, s)?;
        for e in entries {
            if e.tag.is_empty() {
                writeln!(out, "        - {:02}:{:02}:{:02} - {}", e.hh, e.mm, e.ss, e.payload)?;
            } else {
                writeln!(out, "        - {:02}:{:02}:{:02} - [[{}]] >> {}", e.hh, e.mm, e.ss, e.tag, e.payload)?;
            }
        }
    }
    Ok(())
}

fn csv_escape(s: &str) -> String {
    if s.contains(',') || s.contains('"') || s.contains('\n') {
        format!("\"{}\"", s.replace('"', "\"\""))
    } else {
        s.to_string()
    }
}

fn parse_csv_line(line: &str, delim: char) -> Vec<String> {
    let mut out = Vec::new();
    let mut cur = String::new();
    let mut in_q = false;
    let mut chars = line.chars().peekable();
    while let Some(c) = chars.next() {
        if in_q {
            if c == '"' {
                if chars.peek() == Some(&'"') { cur.push('"'); chars.next(); }
                else { in_q = false; }
            } else { cur.push(c); }
        } else if c == '"' { in_q = true; }
        else if c == delim { out.push(std::mem::take(&mut cur)); }
        else { cur.push(c); }
    }
    out.push(cur);
    out
}

fn write_delim(doc: &Doc, out: &mut dyn Write, delim: char) -> io::Result<()> {
    let (y, m, d) = parse_ymd(&doc.date);
    writeln!(out, "timestamp{0}tag{0}payload", delim)?;
    for (_h, (_sum, entries)) in &doc.hours {
        for e in entries {
            let ts = format!("{:04}{:02}{:02}T{:02}{:02}{:02}", y, m, d, e.hh, e.mm, e.ss);
            let p = if delim == ',' { csv_escape(&e.payload) } else { e.payload.replace('\t', " ") };
            writeln!(out, "{}{}{}{}{}", ts, delim, e.tag, delim, p)?;
        }
    }
    Ok(())
}

fn read_delim(path: &Path, delim: char) -> io::Result<Doc> {
    let f = File::open(path)?;
    let mut doc = Doc {
        date: "1970-01-01".into(), day_summary: String::new(),
        created: "00:00:00".into(), hours: BTreeMap::new(),
    };
    for (i, line) in BufReader::new(f).lines().enumerate() {
        let l = line?;
        if i == 0 && l.starts_with("timestamp") { continue; }
        let cols = parse_csv_line(&l, delim);
        if cols.len() < 3 { continue; }
        let ts = cols[0].trim();
        if ts.len() >= 15 {
            if doc.date == "1970-01-01" {
                doc.date = format!("{}-{}-{}", &ts[0..4], &ts[4..6], &ts[6..8]);
                doc.created = format!("{}:{}:{}", &ts[9..11], &ts[11..13], &ts[13..15]);
            }
            let hh: u8 = ts[9..11].parse().unwrap_or(0);
            let mm: u8 = ts[11..13].parse().unwrap_or(0);
            let ss: u8 = ts[13..15].parse().unwrap_or(0);
            doc.hours.entry(hh).or_insert(("(Hourly Summary)".into(), Vec::new()))
                .1.push(Entry { hh, mm, ss, tag: cols[1].clone(), payload: cols[2].clone() });
        }
    }
    Ok(doc)
}

fn write_bin(doc: &Doc, out: &mut dyn Write) -> io::Result<()> {
    out.write_all(BIN_MAGIC)?;
    let (y, m, d) = parse_ymd(&doc.date);
    for (_h, (_sum, entries)) in &doc.hours {
        for e in entries {
            let ts = pack_ts(y, m, d, e.hh, e.mm, e.ss);
            let tb = e.tag.as_bytes();
            let pb = e.payload.as_bytes();
            out.write_all(&ts.to_le_bytes())?;
            out.write_all(&(tb.len() as u16).to_le_bytes())?;
            out.write_all(&(pb.len() as u32).to_le_bytes())?;
            out.write_all(tb)?;
            out.write_all(pb)?;
        }
    }
    Ok(())
}

fn read_bin(path: &Path) -> io::Result<Doc> {
    let mut f = File::open(path)?;
    let mut magic = [0u8; 6];
    f.read_exact(&mut magic)?;
    if &magic != BIN_MAGIC {
        return Err(io::Error::new(io::ErrorKind::InvalidData, "bad magic"));
    }
    let mut doc = Doc {
        date: "1970-01-01".into(), day_summary: String::new(),
        created: "00:00:00".into(), hours: BTreeMap::new(),
    };
    let mut hdr = [0u8; 14];
    while f.read_exact(&mut hdr).is_ok() {
        let ts = u64::from_le_bytes(hdr[0..8].try_into().unwrap());
        let tlen = u16::from_le_bytes(hdr[8..10].try_into().unwrap()) as usize;
        let plen = u32::from_le_bytes(hdr[10..14].try_into().unwrap()) as usize;
        let mut tb = vec![0u8; tlen];
        let mut pb = vec![0u8; plen];
        f.read_exact(&mut tb)?;
        f.read_exact(&mut pb)?;
        let (y, m, d, hh, mm, ss) = unpack_ts(ts);
        if doc.date == "1970-01-01" {
            doc.date = format!("{:04}-{:02}-{:02}", y, m, d);
            doc.created = format!("{:02}:{:02}:{:02}", hh, mm, ss);
        }
        doc.hours.entry(hh).or_insert(("(Hourly Summary)".into(), Vec::new())).1.push(Entry {
            hh, mm, ss,
            tag: String::from_utf8_lossy(&tb).into_owned(),
            payload: String::from_utf8_lossy(&pb).into_owned(),
        });
    }
    Ok(doc)
}

fn collect_files(dir: &Path, ext: &str, out: &mut Vec<PathBuf>) {
    if dir.is_file() {
        if dir.extension().and_then(|e| e.to_str()) == Some(ext) { out.push(dir.to_path_buf()); }
        return;
    }
    if let Ok(rd) = fs::read_dir(dir) {
        for entry in rd.flatten() {
            let p = entry.path();
            if p.is_dir() { collect_files(&p, ext, out); }
            else if p.extension().and_then(|e| e.to_str()) == Some(ext) { out.push(p); }
        }
    }
}

fn non_destructive_path(base: &Path, suffix: &str) -> PathBuf {
    let stem = base.file_stem().and_then(|s| s.to_str()).unwrap_or("out");
    let ext = base.extension().and_then(|s| s.to_str()).unwrap_or("");
    let parent = base.parent().unwrap_or_else(|| Path::new("."));
    let mut n = 0usize;
    loop {
        let name = if n == 0 { format!("{}.{}.{}", stem, suffix, ext) }
                   else { format!("{}.{}_{}.{}", stem, suffix, n, ext) };
        let cand = parent.join(name);
        if !cand.exists() { return cand; }
        n += 1;
    }
}

fn convert_one(src: &Path, from: Fmt, to: Fmt, col: Collision) -> io::Result<&'static str> {
    let doc = match from {
        Fmt::Md => read_md(src)?,
        Fmt::Csv => read_delim(src, ',')?,
        Fmt::Tsv => read_delim(src, '\t')?,
        Fmt::Bin => read_bin(src)?,
    };
    let mut buf = Vec::with_capacity(4096);
    match to {
        Fmt::Md => write_md(&doc, &mut buf)?,
        Fmt::Csv => write_delim(&doc, &mut buf, ',')?,
        Fmt::Tsv => write_delim(&doc, &mut buf, '\t')?,
        Fmt::Bin => write_bin(&doc, &mut buf)?,
    }
    let dst = src.with_extension(to.ext());
    let final_dst = if dst.exists() {
        match col {
            Collision::No => return Ok("skipped"),
            Collision::Yes => non_destructive_path(&dst, "copy"),
            Collision::Compare => {
                if fs::read(&dst).map(|b| b == buf).unwrap_or(false) {
                    return Ok("identical");
                }
                non_destructive_path(&dst, "conflict")
            }
        }
    } else {
        dst
    };
    let mut w = BufWriter::new(File::create(final_dst)?);
    w.write_all(&buf)?;
    w.flush()?;
    Ok("converted")
}

fn main() {
    let args: Vec<String> = env::args().skip(1).collect();
    if args.len() < 3 {
        eprintln!("Usage: lkconvert <from:md|csv|tsv|bin> <to:md|csv|tsv|bin> <path> [--collision=no|yes|compare] [--jobs=N]");
        std::process::exit(2);
    }
    let from = Fmt::from_str(&args[0]).expect("invalid <from> format");
    let to = Fmt::from_str(&args[1]).expect("invalid <to> format");
    let target = PathBuf::from(&args[2]);
    let mut col = Collision::No;
    let mut jobs = thread::available_parallelism().map(|n| n.get()).unwrap_or(4);

    for a in &args[3..] {
        if let Some(v) = a.strip_prefix("--collision=") {
            col = Collision::from_str(v).expect("invalid --collision");
        } else if let Some(v) = a.strip_prefix("--jobs=") {
            jobs = v.parse().unwrap_or(jobs).max(1);
        }
    }

    let mut files = Vec::new();
    collect_files(&target, from.ext(), &mut files);
    let idx = AtomicUsize::new(0);
    let ok = AtomicUsize::new(0);
    let skip = AtomicUsize::new(0);
    let err = AtomicUsize::new(0);

    thread::scope(|s| {
        for _ in 0..jobs.min(files.len().max(1)) {
            s.spawn(|| loop {
                let i = idx.fetch_add(1, Ordering::Relaxed);
                if i >= files.len() { break; }
                match convert_one(&files[i], from, to, col) {
                    Ok("converted") => { ok.fetch_add(1, Ordering::Relaxed); }
                    Ok(_) => { skip.fetch_add(1, Ordering::Relaxed); }
                    Err(e) => {
                        eprintln!("err {}: {}", files[i].display(), e);
                        err.fetch_add(1, Ordering::Relaxed);
                    }
                }
            });
        }
    });

    println!(
        "total={} converted={} skipped={} errors={}",
        files.len(), ok.load(Ordering::Relaxed), skip.load(Ordering::Relaxed), err.load(Ordering::Relaxed)
    );
}
