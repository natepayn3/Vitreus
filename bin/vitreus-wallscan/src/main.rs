// vitreus-wallscan: reads the wallpapers for the picker. One program for the whole folder, instead of an ImageMagick started for every
// wallpaper (and a second one for its colour tags): a picture is decoded once, on one of a few threads, and gives all three things the
// shell wants of it.
//
// What to read comes on its input, a line each, fields apart by tabs, until the input ends:
//
//   ID SRC -                   the picture SRC: its colours only
//   ID SRC OUT TW TH PAD       and its hexagon, written to OUT: the middle of the picture, TW x TH, cut to a pointy-top hexagon, with PAD
//                              transparent pixels all round (a PNG, written beside OUT first and moved over it whole)
//
// What it writes, a line for each, in the order they finish:
//
//   ID ok <square> <whole>     two histograms of at most 32 colours, `count:(r,g,b) count:(r,g,b) …`: of the picture's middle square (the
//                              picker's hue, saturation and brightness) and of the whole picture (the colour tags). The same words
//                              ImageMagick's `histogram:info:` gave, so the shell's rules read either.
//   ID fail <why>              it could not (a kind of picture it does not read, a broken file): the shell asks ImageMagick instead
//
// `vitreus-wallscan N` uses N threads; with no number, half the cores, at least 2 and at most 8.
//
// A JPEG is shrunk while it is decoded (to an eighth, a quarter or a half: whichever still leaves twice the hexagon), which is most of
// what makes a 4K one quick. It ends when its input does, which is also when the shell that started it goes.

use std::io::{self, BufRead, Cursor, Write};
use std::panic::{catch_unwind, AssertUnwindSafe};
use std::sync::{mpsc, Arc, Mutex};
use std::{fs, thread};

use image::imageops::{self, FilterType};
use image::{GenericImageView, ImageFormat, ImageReader, Rgba, RgbaImage};

const MAX_FILE: u64 = 512 << 20; // a file bigger than this is not read
const MAX_ALLOC: u64 = 1 << 30; // nor a picture that needs more than this decoded
const COLOURS: usize = 32;
const SWATCH: u32 = 100; // the histograms are of a picture this big, as they were

struct Hex {
    out: String,
    tw: u32,
    th: u32,
    pad: u32,
}

struct Job {
    id: String,
    src: String,
    hex: Option<Hex>,
}

fn parse(line: &str) -> Option<Job> {
    let mut f = line.split('\t');
    let id = f.next()?.to_string();
    let src = f.next()?.to_string();
    let out = f.next()?;
    if id.is_empty() || src.is_empty() {
        return None;
    }
    let hex = if out == "-" {
        None
    } else {
        let mut n = || f.next()?.trim().parse::<u32>().ok();
        let (tw, th, pad) = (n()?, n()?, n()?);
        if tw == 0 || th == 0 || tw > 2048 || th > 2048 || pad > 64 {
            return None;
        }
        Some(Hex { out: out.to_string(), tw, th, pad })
    };
    Some(Job { id, src, hex })
}

// A JPEG, shrunk while it is decoded so that its short side is still at least `want`.
fn load_jpeg(bytes: &[u8], want: u32) -> Result<RgbaImage, String> {
    use jpeg_decoder::PixelFormat;
    let mut dec = jpeg_decoder::Decoder::new(bytes);
    dec.read_info().map_err(|e| e.to_string())?;
    let info = dec.info().ok_or("no header")?;
    let (w, h) = (info.width as u32, info.height as u32);
    let short = w.min(h).max(1);
    if short > want {
        // (it takes the smallest of 1/8, 1/4, 1/2 and 1 that is no smaller than what is asked, on both sides)
        let rw = (w as u64 * want as u64).div_ceil(short as u64) as u16;
        let rh = (h as u64 * want as u64).div_ceil(short as u64) as u16;
        dec.scale(rw.max(1), rh.max(1)).map_err(|e| e.to_string())?;
    }
    let px = dec.decode().map_err(|e| e.to_string())?;
    let info = dec.info().ok_or("no header")?;
    let (w, h) = (info.width as u32, info.height as u32);
    let n = w as usize * h as usize;
    let mut out = vec![255u8; n * 4];
    match info.pixel_format {
        PixelFormat::RGB24 if px.len() >= n * 3 => {
            for (o, p) in out.chunks_exact_mut(4).zip(px.chunks_exact(3)) {
                o[..3].copy_from_slice(p);
            }
        }
        PixelFormat::L8 if px.len() >= n => {
            for (o, p) in out.chunks_exact_mut(4).zip(px.iter()) {
                o[0] = *p;
                o[1] = *p;
                o[2] = *p;
            }
        }
        _ => return Err("a JPEG that is neither RGB nor grey".into()), // CMYK, 16 bits: the other decoder's
    }
    RgbaImage::from_raw(w, h, out).ok_or_else(|| "bad size".into())
}

fn load(path: &str, want: u32) -> Result<RgbaImage, String> {
    let meta = fs::metadata(path).map_err(|e| e.to_string())?;
    if meta.len() > MAX_FILE {
        return Err("too big a file".into());
    }
    let bytes = fs::read(path).map_err(|e| e.to_string())?;
    let format = image::guess_format(&bytes).map_err(|e| e.to_string())?;
    if format == ImageFormat::Jpeg {
        if let Ok(img) = load_jpeg(&bytes, want) {
            return Ok(img);
        }
    }
    let mut reader = ImageReader::with_format(Cursor::new(&bytes[..]), format);
    let mut limits = image::Limits::default();
    limits.max_alloc = Some(MAX_ALLOC);
    reader.limits(limits);
    // (an animated one gives its first picture, as `[0]` asked of ImageMagick)
    Ok(reader.decode().map_err(|e| e.to_string())?.into_rgba8())
}

// At most 32 colours that stand for the picture, and how many pixels each stands for: median cut (the box whose colours are furthest
// apart is cut in two at its middle pixel, until there are 32). Each box says the mean of its pixels.
fn histogram(img: &RgbaImage) -> String {
    let mut px: Vec<[u8; 3]> = img.pixels().map(|p| [p[0], p[1], p[2]]).collect();
    if px.is_empty() {
        return String::new();
    }
    fn spread(s: &[[u8; 3]]) -> (usize, u8) {
        let (mut lo, mut hi) = ([255u8; 3], [0u8; 3]);
        for p in s {
            for c in 0..3 {
                lo[c] = lo[c].min(p[c]);
                hi[c] = hi[c].max(p[c]);
            }
        }
        let mut best = (0, 0);
        for c in 0..3 {
            if hi[c] - lo[c] > best.1 {
                best = (c, hi[c] - lo[c]);
            }
        }
        best
    }
    let mut boxes: Vec<(usize, usize)> = vec![(0, px.len())];
    while boxes.len() < COLOURS {
        // the box to cut: the one with the widest channel, counting how many pixels it holds too (a big plain sky is cut before a
        // handful of odd pixels)
        let mut pick = None;
        let mut most = 0.0f64;
        for (i, &(a, b)) in boxes.iter().enumerate() {
            if b - a < 2 {
                continue;
            }
            let (c, range) = spread(&px[a..b]);
            let score = range as f64 * ((b - a) as f64).sqrt();
            if range > 0 && score > most {
                most = score;
                pick = Some((i, c));
            }
        }
        let Some((i, c)) = pick else { break };
        let (a, b) = boxes[i];
        let s = &mut px[a..b];
        s.sort_unstable_by_key(|p| p[c]);
        // at the middle pixel, moved off a run of the same value so neither half is empty of a colour the other has all of
        let mut mid = s.len() / 2;
        let v = s[mid][c];
        if s[0][c] == v {
            while mid < s.len() && s[mid][c] == v {
                mid += 1;
            }
        } else {
            while mid > 0 && s[mid - 1][c] == v {
                mid -= 1;
            }
        }
        if mid == 0 || mid >= s.len() {
            break;
        }
        boxes[i] = (a, a + mid);
        boxes.push((a + mid, b));
    }
    let mut out = String::new();
    for &(a, b) in &boxes {
        let n = (b - a) as u64;
        let mut sum = [0u64; 3];
        for p in &px[a..b] {
            for c in 0..3 {
                sum[c] += p[c] as u64;
            }
        }
        if !out.is_empty() {
            out.push(' ');
        }
        out.push_str(&format!("{}:({},{},{})", n, (sum[0] + n / 2) / n, (sum[1] + n / 2) / n, (sum[2] + n / 2) / n));
    }
    out
}

// How much of the pixel at x, y a pointy-top hexagon filling tw x th covers, 0 to 1 (sixteen points of it are asked).
fn coverage(x: u32, y: u32, tw: f32, th: f32) -> f32 {
    let hw = tw / 2.0;
    let mut inside = 0;
    for sy in 0..4 {
        for sx in 0..4 {
            let px = x as f32 + (sx as f32 + 0.5) / 4.0;
            let py = y as f32 + (sy as f32 + 0.5) / 4.0;
            let slope = th * 0.25 * ((px - hw).abs() / hw); // how far the slanted sides have come in at this column
            if py >= slope && py <= th - slope {
                inside += 1;
            }
        }
    }
    inside as f32 / 16.0
}

fn write_hex(mid: &RgbaImage, hex: &Hex) -> Result<(), String> {
    // the square covers the hexagon's box (the taller of its sides), and the middle of that is kept
    let side = hex.tw.max(hex.th);
    let small = if mid.width() == side { mid.clone() } else { imageops::resize(mid, side, side, FilterType::Lanczos3) };
    let (x0, y0) = ((side - hex.tw) / 2, (side - hex.th) / 2);
    let mut out = RgbaImage::from_pixel(hex.tw + 2 * hex.pad, hex.th + 2 * hex.pad, Rgba([0, 0, 0, 0]));
    for y in 0..hex.th {
        for x in 0..hex.tw {
            let cov = coverage(x, y, hex.tw as f32, hex.th as f32);
            if cov <= 0.0 {
                continue;
            }
            let mut p = *small.get_pixel(x0 + x, y0 + y);
            p[3] = (p[3] as f32 * cov + 0.5) as u8;
            if p[3] > 0 {
                out.put_pixel(x + hex.pad, y + hex.pad, p);
            }
        }
    }
    // beside it first: the scene never reads half a picture
    let part = format!("{}.part", hex.out);
    let done = out.save_with_format(&part, ImageFormat::Png).map_err(|e| e.to_string()).and_then(|_| fs::rename(&part, &hex.out).map_err(|e| e.to_string()));
    if done.is_err() {
        let _ = fs::remove_file(&part);
    }
    done
}

fn work(job: &Job) -> Result<String, String> {
    let side = job.hex.as_ref().map_or(SWATCH, |h| h.tw.max(h.th).max(SWATCH));
    let img = load(&job.src, side * 2)?;
    let (w, h) = img.dimensions();
    if w == 0 || h == 0 {
        return Err("an empty picture".into());
    }
    // the whole picture, fitted into the swatch
    let k = SWATCH as f32 / w.max(h) as f32;
    let whole = imageops::thumbnail(&img, ((w as f32 * k).round() as u32).max(1), ((h as f32 * k).round() as u32).max(1));
    // its middle square: brought to twice the hexagon by averaging (cheap, whatever the picture's size), the rest is from that
    let s = w.min(h);
    let square = img.view((w - s) / 2, (h - s) / 2, s, s);
    let mid = if s > side * 2 { imageops::thumbnail(&*square, side * 2, side * 2) } else { square.to_image() };
    let swatch = imageops::thumbnail(&mid, SWATCH, SWATCH);
    if let Some(hex) = &job.hex {
        write_hex(&mid, hex)?;
    }
    Ok(format!("{}\t{}", histogram(&swatch), histogram(&whole)))
}

fn main() {
    let threads = std::env::args()
        .nth(1)
        .and_then(|a| a.parse::<usize>().ok())
        .unwrap_or_else(|| thread::available_parallelism().map_or(2, |n| n.get() / 2))
        .clamp(1, 64);
    let threads = if std::env::args().len() > 1 { threads } else { threads.clamp(2, 8) };
    std::panic::set_hook(Box::new(|_| {})); // a decoder that gives up on a file is a `fail` line, not words on the error output

    let (tx, rx) = mpsc::channel::<Job>();
    let rx = Arc::new(Mutex::new(rx));
    let out = Arc::new(Mutex::new(io::stdout()));
    let say = |out: &Mutex<io::Stdout>, line: String| {
        let mut o = out.lock().unwrap_or_else(|e| e.into_inner());
        if writeln!(o, "{line}").and_then(|_| o.flush()).is_err() {
            std::process::exit(0); // nobody reads any more
        }
    };
    let workers: Vec<_> = (0..threads)
        .map(|_| {
            let (rx, out) = (rx.clone(), out.clone());
            thread::spawn(move || loop {
                let job = match rx.lock().unwrap_or_else(|e| e.into_inner()).recv() {
                    Ok(job) => job,
                    Err(_) => return,
                };
                let line = match catch_unwind(AssertUnwindSafe(|| work(&job))) {
                    Ok(Ok(found)) => format!("{}\tok\t{}", job.id, found),
                    Ok(Err(why)) => format!("{}\tfail\t{}", job.id, why.replace(['\t', '\n', '\r'], " ")),
                    Err(_) => format!("{}\tfail\tthe decoder gave up", job.id),
                };
                say(&out, line);
            })
        })
        .collect();

    for line in io::stdin().lock().lines() {
        let Ok(line) = line else { break };
        match parse(&line) {
            Some(job) => {
                if tx.send(job).is_err() {
                    break;
                }
            }
            None => {
                if let Some(id) = line.split('\t').next().filter(|id| !id.is_empty()) {
                    say(&out, format!("{id}\tfail\tnot a line this reads"));
                }
            }
        }
    }
    drop(tx);
    for w in workers {
        let _ = w.join();
    }
}
