//! vitreus-mail: new mail as desktop notifications, for the Vitreus inbox (the dashboard's Notifications tab).
//!
//!   vitreus-mail add [EMAIL]   add an account: finds its server, stores its password in the keyring (secret-tool), checks it logs in
//!   vitreus-mail add --stdin EMAIL   the same without a terminal (Settings > Notifications): the password on the input, `ok`/`error` on one line
//!   vitreus-mail list [--json] the accounts
//!   vitreus-mail remove EMAIL  forget one (and its password)
//!   vitreus-mail test          log in to each and say how many are unread
//!   vitreus-mail watch         stay connected (IMAP IDLE) and announce each new message; what it runs as (systemd --user, vitreus-mail.service)
//!   vitreus-mail demo          one made-up message as a notification, to see its buttons work (no account is touched)
//!
//! Each new, unread message in INBOX becomes a notification: the subject as its title, who sent it and the start of what it says as its body,
//! and four buttons: Open (the message in the webmail, or the mail client), Mark read, Archive and Delete. The buttons are done here, over a
//! connection of their own, when the notification server says one was pressed. Accounts are in ~/.config/vitreus-mail/accounts.toml (no
//! passwords: those are in the Secret Service keyring); where each account got to is in ~/.local/state/vitreus-mail/state.json, so mail that
//! came while it was not running is announced when it starts (the ten newest at most), and the first time what is unread (the ten newest).
//! The same file keeps which notification is which message, so the buttons of one shown before the watcher was started again still work.

use native_tls::TlsConnector;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::io::{self, BufRead, Read, Write};
use std::net::{TcpStream, ToSocketAddrs};
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::{Duration, Instant};
use zbus::blocking::{Connection, MessageIterator};
use zbus::zvariant::Value;
use zbus::MatchRule;

type Session = imap::Session<Wire>;

/// How long a server may take to answer before the connection counts as dead (a laptop woken up, a VPN switched: nothing says it closed).
const ANSWER_WAIT: Duration = Duration::from_secs(60);
/// How long an IDLE is left before it is renewed. A renewal that is not answered is how a silent connection is found out, so this is short
/// (the RFC allows 29 minutes).
const IDLE_RENEW: Duration = Duration::from_secs(9 * 60);

/// The connection, with a wait on every read. imap's IDLE sets its own wait (the renewal) and takes it off when it is done, which would
/// leave every later read waiting for ever: here "no wait" puts ours back instead.
struct Wire(native_tls::TlsStream<TcpStream>);
impl Read for Wire {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> { self.0.read(buf) }
}
impl Write for Wire {
    fn write(&mut self, buf: &[u8]) -> io::Result<usize> { self.0.write(buf) }
    fn flush(&mut self) -> io::Result<()> { self.0.flush() }
}
impl imap::extensions::idle::SetReadTimeout for Wire {
    fn set_read_timeout(&mut self, t: Option<Duration>) -> imap::error::Result<()> {
        self.0.get_ref().set_read_timeout(Some(t.unwrap_or(ANSWER_WAIT))).map_err(imap::Error::Io)
    }
}

#[derive(Serialize, Deserialize, Clone, Debug)]
struct Account {
    email: String,
    host: String,
    #[serde(default = "default_port")]
    port: u16,
    /// The name the notifications go under (their app): "Gmail", "iCloud Mail"…
    label: String,
    /// What Open opens: "gmail" (the message itself), a URL (the webmail), or "" for the default mail client.
    #[serde(default)]
    web: String,
    /// The login name, when it is not the address.
    #[serde(default)]
    user: String,
}
fn default_port() -> u16 { 993 }

#[derive(Serialize, Deserialize, Default)]
struct Accounts {
    #[serde(default, rename = "account")]
    accounts: Vec<Account>,
}

#[derive(Serialize, Deserialize, Default, Clone, Copy)]
struct Mark {
    validity: u32,
    last: u32,
}

fn home() -> PathBuf { PathBuf::from(std::env::var("HOME").unwrap_or_else(|_| ".".into())) }
fn config_path() -> PathBuf {
    std::env::var("XDG_CONFIG_HOME").map(PathBuf::from).unwrap_or_else(|_| home().join(".config")).join("vitreus-mail/accounts.toml")
}
fn state_path() -> PathBuf {
    std::env::var("XDG_STATE_HOME").map(PathBuf::from).unwrap_or_else(|_| home().join(".local/state")).join("vitreus-mail/state.json")
}
fn load_accounts() -> Accounts {
    std::fs::read_to_string(config_path()).ok().and_then(|s| toml::from_str(&s).ok()).unwrap_or_default()
}
fn save_accounts(a: &Accounts) -> io::Result<()> {
    let p = config_path();
    std::fs::create_dir_all(p.parent().unwrap())?;
    std::fs::write(&p, toml::to_string_pretty(a).map_err(io::Error::other)?)
}
/// A notification that is showing, and the message it is about: what its buttons act on.
#[derive(Serialize, Deserialize, Clone, PartialEq, Debug)]
struct Note {
    id: u32,
    email: String,
    uid: u32,
    /// The mailbox's UIDVALIDITY when it was announced: a UID means nothing once the server has renumbered.
    validity: u32,
    msgid: String,
    #[serde(default)]
    subject: String,
}

/// state.json: where each account got to, and the notifications that are showing with the notification server they were sent to
/// (ids are only that server's: a new one counts from 1 again).
#[derive(Serialize, Deserialize, Default)]
#[serde(deny_unknown_fields)]
struct State {
    #[serde(default)]
    marks: HashMap<String, Mark>,
    #[serde(default)]
    server: String,
    #[serde(default)]
    notes: Vec<Note>,
}

/// (The file was only the marks, by address, before the notes were kept in it: that is still read.)
fn parse_state(s: &str) -> State {
    if let Ok(st) = serde_json::from_str::<State>(s) { return st; }
    serde_json::from_str::<HashMap<String, Mark>>(s).map(|marks| State { marks, ..State::default() }).unwrap_or_default()
}
fn load_state() -> State { std::fs::read_to_string(state_path()).map(|s| parse_state(&s)).unwrap_or_default() }
/// Read, change and write back, one at a time (each account has a thread of its own).
fn update_state(change: impl FnOnce(&mut State)) {
    static LOCK: Mutex<()> = Mutex::new(());
    let _g = LOCK.lock().unwrap();
    let mut all = load_state();
    change(&mut all);
    let p = state_path();
    let _ = std::fs::create_dir_all(p.parent().unwrap());
    let tmp = p.with_extension("tmp");
    if std::fs::write(&tmp, serde_json::to_string_pretty(&all).unwrap_or_default()).is_ok() {
        let _ = std::fs::rename(tmp, p);
    }
}
fn save_mark(email: &str, m: Mark) { update_state(|s| { s.marks.insert(email.to_owned(), m); }); }
/// The notes worth keeping from the last run: none if the notification server is another one now (its ids would be other notifications),
/// and not those of an account that has been removed.
fn kept_notes(st: &State, server: &str, accounts: &[Account]) -> Vec<Note> {
    if st.server != server { return vec![]; }
    st.notes.iter().filter(|n| accounts.iter().any(|a| a.email == n.email)).cloned().collect()
}

// ── passwords: the keyring (secret-tool, libsecret's), or without one a file only its owner can read ──
fn secrets_path() -> PathBuf { config_path().with_file_name("passwords.json") }
fn keyring_up() -> bool {
    Command::new("busctl").args(["--user", "status", "org.freedesktop.secrets"]).stdout(Stdio::null()).stderr(Stdio::null()).status().map(|s| s.success()).unwrap_or(false)
}
fn file_passwords() -> HashMap<String, String> {
    std::fs::read_to_string(secrets_path()).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}
fn write_file_passwords(all: &HashMap<String, String>) -> io::Result<()> {
    use std::os::unix::fs::{OpenOptionsExt, PermissionsExt};
    let p = secrets_path();
    std::fs::create_dir_all(p.parent().unwrap())?;
    std::fs::set_permissions(p.parent().unwrap(), std::fs::Permissions::from_mode(0o700))?;
    let mut f = std::fs::OpenOptions::new().write(true).create(true).truncate(true).mode(0o600).open(&p)?;
    f.write_all(serde_json::to_string_pretty(all).unwrap_or_default().as_bytes())?;
    std::fs::set_permissions(&p, std::fs::Permissions::from_mode(0o600))
}
fn password(email: &str) -> Option<String> {
    if let Ok(out) = Command::new("secret-tool").args(["lookup", "service", "vitreus-mail", "account", email]).stderr(Stdio::null()).output() {
        let p = String::from_utf8_lossy(&out.stdout).trim_end_matches(['\n', '\r']).to_owned();
        if !p.is_empty() { return Some(p); }
    }
    file_passwords().get(email).cloned()
}
/// Typed without being shown.
fn ask_secret(q: &str) -> String {
    print!("{q}");
    let _ = io::stdout().flush();
    let tty = || std::fs::File::open("/dev/tty").map(Stdio::from).unwrap_or(Stdio::inherit());
    let _ = Command::new("stty").arg("-echo").stdin(tty()).status();
    let mut s = String::new();
    let _ = io::stdin().lock().read_line(&mut s);
    let _ = Command::new("stty").arg("echo").stdin(tty()).status();
    println!();
    s.trim_end_matches(['\n', '\r']).to_owned()
}
fn store_password(email: &str, pass: &str) -> Result<&'static str, String> {
    let mut kept = "a file only you can read (no keyring is running)";
    if keyring_up() {
        // (a keyring without secret-tool, or one that refuses: the file, like without one)
        kept = "a file only you can read (the keyring did not take it)";
        match Command::new("secret-tool")
            .args(["store", "--label", &format!("Vitreus Mail: {email}"), "service", "vitreus-mail", "account", email])
            .stdin(Stdio::piped())
            .stderr(Stdio::null())
            .spawn()
        {
            Ok(mut c) => {
                let _ = c.stdin.take().unwrap().write_all(pass.as_bytes());
                if c.wait().map(|s| s.success()).unwrap_or(false) {
                    // (an older one in the file would never be read again, and should not be left lying there)
                    let mut all = file_passwords();
                    if all.remove(email).is_some() { let _ = write_file_passwords(&all); }
                    return Ok("the keyring");
                }
            }
            Err(_) => kept = "a file only you can read (secret-tool, libsecret's, is not installed)",
        }
    }
    let mut all = file_passwords();
    all.insert(email.to_owned(), pass.to_owned());
    write_file_passwords(&all).map_err(|e| e.to_string())?;
    Ok(kept)
}
fn forget_password(email: &str) {
    let _ = Command::new("secret-tool").args(["clear", "service", "vitreus-mail", "account", email]).stderr(Stdio::null()).status();
    let mut all = file_passwords();
    if all.remove(email).is_some() { let _ = write_file_passwords(&all); }
}

// ── IMAP ──
/// The socket: each address tried for 20 s, then a wait on every read and write, and the kernel asked to notice a peer that is gone
/// (a probe after a minute of silence; 90 s unanswered and the connection is an error) so that a read with no wait of ours ends too.
fn connect(host: &str, port: u16) -> Result<TcpStream, String> {
    let addrs = (host, port).to_socket_addrs().map_err(|e| format!("{host}: {e}"))?;
    let mut why = "no address".to_owned();
    for addr in addrs {
        match TcpStream::connect_timeout(&addr, Duration::from_secs(20)) {
            Ok(tcp) => {
                let _ = tcp.set_read_timeout(Some(ANSWER_WAIT));
                let _ = tcp.set_write_timeout(Some(ANSWER_WAIT));
                let sock = socket2::SockRef::from(&tcp);
                let _ = sock.set_tcp_keepalive(&socket2::TcpKeepalive::new().with_time(Duration::from_secs(60)).with_interval(Duration::from_secs(10)).with_retries(3));
                let _ = sock.set_tcp_user_timeout(Some(Duration::from_secs(90)));
                return Ok(tcp);
            }
            Err(e) => why = e.to_string(),
        }
    }
    Err(format!("{host}: {why}"))
}

/// What went wrong, in words: a wait that ran out is only "Resource temporarily unavailable" from the system.
fn imap_err(e: imap::Error) -> String {
    match &e {
        imap::Error::Io(io) if matches!(io.kind(), io::ErrorKind::WouldBlock | io::ErrorKind::TimedOut) => "the server stopped answering".to_owned(),
        _ => e.to_string(),
    }
}

fn login(a: &Account) -> Result<Session, String> {
    let pass = password(&a.email).ok_or_else(|| format!("no password for {} (vitreus-mail add {})", a.email, a.email))?;
    login_with(a, &pass)
}
fn login_with(a: &Account, pass: &str) -> Result<Session, String> {
    let tls = TlsConnector::new().map_err(|e| e.to_string())?;
    let tcp = connect(&a.host, a.port)?;
    let stream = tls.connect(&a.host, tcp).map_err(|e| format!("{}: {e}", a.host))?;
    let mut client = imap::Client::new(Wire(stream));
    client.read_greeting().map_err(|e| format!("{}: {}", a.host, imap_err(e)))?;
    let user = if a.user.is_empty() { &a.email } else { &a.user };
    let mut s = client.login(user, pass).map_err(|(e, _)| match e {
        imap::Error::Io(_) => format!("{}: {}", a.host, imap_err(e)),
        e => format!("login refused for {}: {e}", a.email),
    })?;
    let _ = s.debug;
    s.debug = false;
    Ok(s)
}

/// The special folder with this attribute (\Trash, \Archive, \All), else the first of these names that exists.
fn special(s: &mut Session, attr: &str, names: &[&str]) -> Option<String> {
    let list = s.list(Some(""), Some("*")).ok()?;
    for n in list.iter() {
        if n.attributes().iter().any(|x| matches!(x, imap::types::NameAttribute::Custom(c) if c.eq_ignore_ascii_case(attr))) {
            return Some(n.name().to_owned());
        }
    }
    for want in names {
        if let Some(n) = list.iter().find(|n| n.name().eq_ignore_ascii_case(want)) { return Some(n.name().to_owned()); }
    }
    None
}

fn move_to(s: &mut Session, uid: u32, folder: &str) -> Result<(), String> {
    let has_move = s.capabilities().map(|c| c.has_str("MOVE")).unwrap_or(false);
    let set = uid.to_string();
    if has_move {
        s.uid_mv(&set, folder).map_err(|e| e.to_string())
    } else {
        s.uid_copy(&set, folder).map_err(|e| e.to_string())?;
        s.uid_store(&set, "+FLAGS.SILENT (\\Deleted)").map_err(|e| e.to_string())?;
        // Only this one is taken out (UID EXPUNGE): a plain EXPUNGE would also remove, for good, every message another mail client has
        // marked deleted and not yet emptied. A server without it keeps ours marked deleted, for that client or the server to clear.
        if s.capabilities().map(|c| c.has_str("UIDPLUS")).unwrap_or(false) { s.uid_expunge(&set).map_err(|e| e.to_string())?; }
        Ok(())
    }
}

/// One of a notification's buttons, done on a connection of its own (the watcher's is busy idling).
fn act(a: &Account, n: &Note, what: &str) -> Result<(), String> {
    if what == "default" {
        open(a, &n.msgid);
        return Ok(());
    }
    let uid = n.uid;
    let mut s = login(a)?;
    let mb = s.select("INBOX").map_err(imap_err)?;
    if n.validity != 0 && mb.uid_validity.is_some_and(|v| v != n.validity) {
        let _ = s.logout();
        return Err("the server has renumbered the mailbox since".into());
    }
    let set = uid.to_string();
    let r = match what {
        "read" => s.uid_store(&set, "+FLAGS.SILENT (\\Seen)").map(|_| ()).map_err(|e| e.to_string()),
        "archive" => {
            // Gmail: out of INBOX is archived (it stays in All Mail); elsewhere the \Archive folder
            if a.host.ends_with("gmail.com") {
                special(&mut s, "\\All", &["[Gmail]/All Mail", "[Google Mail]/All Mail"]).ok_or("no All Mail folder".to_string()).and_then(|f| move_to(&mut s, uid, &f))
            } else {
                special(&mut s, "\\Archive", &["Archive", "Archives", "INBOX.Archive"]).ok_or("no Archive folder".to_string()).and_then(|f| move_to(&mut s, uid, &f))
            }
        }
        "trash" => special(&mut s, "\\Trash", &["[Gmail]/Trash", "[Google Mail]/Bin", "Trash", "Deleted Messages", "Deleted Items", "INBOX.Trash"])
            .ok_or("no Trash folder".to_string())
            .and_then(|f| move_to(&mut s, uid, &f)),
        _ => Ok(()),
    };
    let _ = s.logout();
    r
}

fn open(a: &Account, msgid: &str) {
    let url = match a.web.as_str() {
        "gmail" => {
            let id: String = msgid.trim_matches(['<', '>']).bytes().map(|b| if b.is_ascii_alphanumeric() || b"-._~".contains(&b) { (b as char).to_string() } else { format!("%{b:02X}") }).collect();
            format!("https://mail.google.com/mail/u/{}/#search/rfc822msgid%3A{}", a.email, id)
        }
        "" => {
            // No webmail is known: the mail client that is set for mailto links is started, if there is one. (`xdg-open mailto:` would
            // open a new, empty message in it, or a browser's sign-in page.)
            if let Ok(out) = Command::new("xdg-mime").args(["query", "default", "x-scheme-handler/mailto"]).stderr(Stdio::null()).output() {
                let app = String::from_utf8_lossy(&out.stdout).trim().trim_end_matches(".desktop").to_owned();
                if !app.is_empty() { let _ = Command::new("gtk-launch").arg(app).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn(); }
            }
            return;
        }
        w => w.to_owned(),
    };
    let _ = Command::new("xdg-open").arg(url).stdin(Stdio::null()).stdout(Stdio::null()).stderr(Stdio::null()).spawn();
}

// ── a message, read ──
struct Mail {
    uid: u32,
    msgid: String,
    from: String,
    subject: String,
    text: String,
}

fn read_mail(uid: u32, raw: &[u8]) -> Mail {
    let parsed = mailparse::parse_mail(raw);
    let (mut from, mut subject, mut msgid, mut text) = (String::new(), String::new(), String::new(), String::new());
    if let Ok(m) = &parsed {
        use mailparse::MailHeaderMap;
        subject = m.headers.get_first_value("Subject").unwrap_or_default();
        msgid = m.headers.get_first_value("Message-ID").unwrap_or_default();
        if let Some(h) = m.headers.get_first_header("From") {
            from = match mailparse::addrparse_header(h) {
                Ok(list) => match list.iter().next() {
                    Some(mailparse::MailAddr::Single(s)) => s.display_name.clone().filter(|d| !d.trim().is_empty()).unwrap_or_else(|| s.addr.clone()),
                    Some(mailparse::MailAddr::Group(g)) => g.group_name.clone(),
                    None => String::new(),
                },
                Err(_) => h.get_value(),
            };
        }
        text = body_text(m);
    }
    let text: String = squeeze(&plain(&text)).chars().take(1500).collect();
    let (from, subject) = (one_line(&from), one_line(&subject));
    Mail { uid, msgid, from, subject: if subject.is_empty() { "(no subject)".into() } else { subject }, text }
}

/// Without what a notification cannot carry: a NUL makes the bus refuse the whole message, and the other control characters draw as boxes.
/// Line ends stay, a tab is a space.
fn plain(s: &str) -> String {
    s.chars().filter_map(|c| match c { '\n' => Some('\n'), '\t' => Some(' '), c if c.is_control() => None, c => Some(c) }).collect()
}
/// The same for a subject or a name, which are one line.
fn one_line(s: &str) -> String { plain(s).replace('\n', " ").trim().to_owned() }

/// The plain text of a message: its text/plain part, else its HTML with the tags taken out.
fn body_text(m: &mailparse::ParsedMail) -> String {
    fn find<'a>(m: &'a mailparse::ParsedMail<'a>, ty: &str) -> Option<&'a mailparse::ParsedMail<'a>> {
        if m.subparts.is_empty() {
            let disp = m.get_content_disposition().disposition;
            return (m.ctype.mimetype.eq_ignore_ascii_case(ty) && disp != mailparse::DispositionType::Attachment).then_some(m);
        }
        m.subparts.iter().find_map(|p| find(p, ty))
    }
    if let Some(p) = find(m, "text/plain") {
        if let Ok(b) = p.get_body() { if !b.trim().is_empty() { return b; } }
    }
    if let Some(p) = find(m, "text/html") {
        if let Ok(b) = p.get_body() { return strip_html(&b); }
    }
    String::new()
}

fn strip_html(h: &str) -> String {
    let mut out = String::with_capacity(h.len() / 3);
    let lower = h.to_ascii_lowercase();
    let b = h.as_bytes();
    let mut i = 0;
    while i < b.len() {
        if b[i] == b'<' {
            // skip what is never read: <style>…</style>, <script>…</script>, <head>…</head>, comments
            let rest = &lower[i..];
            let mut skipped = false;
            for (open, close) in [("<style", "</style>"), ("<script", "</script>"), ("<head", "</head>"), ("<!--", "-->")] {
                // (the tag itself, not one that starts the same: <header> is not <head>)
                let whole = open == "<!--" || matches!(rest.as_bytes().get(open.len()), Some(b'>' | b'/' | b' ' | b'\t' | b'\n' | b'\r') | None);
                if rest.starts_with(open) && whole {
                    i = rest.find(close).map(|k| i + k + close.len()).unwrap_or(b.len());
                    skipped = true;
                    break;
                }
            }
            if skipped { continue; }
            let end = h[i..].find('>').map(|k| i + k + 1).unwrap_or(b.len());
            let tag = &lower[i..end];
            if tag.starts_with("<br") || tag.starts_with("<p") || tag.starts_with("</p") || tag.starts_with("<div") || tag.starts_with("</div") || tag.starts_with("<tr") || tag.starts_with("<li") || tag.starts_with("<h") {
                out.push('\n');
            }
            i = end;
        } else {
            let next = h[i..].find('<').map(|k| i + k).unwrap_or(b.len());
            out.push_str(&h[i..next]);
            i = next;
        }
    }
    decode_entities(&out)
}

/// `&amp;`, `&#8217;`, `&#x2019;` and the like as the characters they stand for; what is not one of them stays as it is written.
fn decode_entities(s: &str) -> String {
    fn entity(name: &str) -> Option<char> {
        if let Some(num) = name.strip_prefix('#') {
            let n = match num.strip_prefix(['x', 'X']) {
                Some(hex) => u32::from_str_radix(hex, 16).ok()?,
                None => num.parse().ok()?,
            };
            return if n == 160 { Some(' ') } else { char::from_u32(n).filter(|c| *c != '\0') };
        }
        Some(match name {
            "nbsp" => ' ', "amp" => '&', "lt" => '<', "gt" => '>', "quot" => '"', "apos" => '\'',
            "zwnj" => '\u{200c}', "rsquo" => '’', "lsquo" => '‘', "rdquo" => '”', "ldquo" => '“', "mdash" => '—', "ndash" => '–', "hellip" => '…',
            _ => return None,
        })
    }
    let mut out = String::with_capacity(s.len());
    let mut rest = s;
    while let Some(k) = rest.find('&') {
        out.push_str(&rest[..k]);
        rest = &rest[k..];
        // a name or a number, up to the `;` that ends it (none is longer than this)
        let end = rest.bytes().take(12).position(|b| b == b';');
        match end.and_then(|e| entity(&rest[1..e]).map(|c| (e, c))) {
            Some((e, c)) => { out.push(c); rest = &rest[e + 1..]; }
            None => { out.push('&'); rest = &rest[1..]; }
        }
    }
    out.push_str(rest);
    out
}

/// Lines trimmed, blank runs squeezed to one, invisible padding (preheader spacers) and Gmail's `[image: Google]` placeholders taken out.
fn squeeze(s: &str) -> String {
    let mut s = s.to_owned();
    while let Some(k) = s.find("[image:") {
        let end = s[k..].find(']').map(|e| k + e + 1).unwrap_or(s.len());
        s.replace_range(k..end, "");
    }
    let s: String = s.chars().filter(|c| !matches!(c, '\u{200b}' | '\u{200c}' | '\u{200d}' | '\u{034f}' | '\u{feff}' | '\u{00ad}' | '\r')).collect();
    let mut out = String::new();
    let mut blank = 0;
    for line in s.lines() {
        let l = line.split_whitespace().collect::<Vec<_>>().join(" ");
        if l.is_empty() {
            blank += 1;
            continue;
        }
        if !out.is_empty() { out.push_str(if blank > 0 { "\n\n" } else { "\n" }); }
        blank = 0;
        out.push_str(&l);
    }
    out
}

// ── notifications ──
fn icon_for(a: &Account) -> String {
    let want: &[&str] = if a.host.ends_with("gmail.com") { &["gmail", "internet-mail"] } else { &["internet-mail", "mail-client"] };
    for name in want {
        for dir in ["/usr/share/icons/Papirus/64x64/apps", "/usr/share/icons/hicolor/scalable/apps", "/usr/share/icons/hicolor/256x256/apps"] {
            for ext in ["svg", "png"] {
                let p = format!("{dir}/{name}.{ext}");
                if std::path::Path::new(&p).exists() { return p; }
            }
        }
    }
    "internet-mail".into()
}

fn notify(bus: &Connection, a: &Account, m: &Mail) -> zbus::Result<u32> {
    //  Many mails open with the sender's name (a brand header, "DoorDash"): drop those lines so it is not shown twice under the sender.
    let same = |l: &str| l.trim().eq_ignore_ascii_case(m.from.trim());
    let mut text = m.text.trim_start();
    while let Some(first) = text.lines().next() {
        if !same(first) { break; }
        text = text[first.len()..].trim_start();
    }
    let body = if text.is_empty() { m.from.clone() } else { format!("{}\n\n{}", m.from, text) };
    let mut actions = vec![];
    actions.extend(["default", "Open"]);
    actions.extend(["read", "Mark read", "archive", "Archive", "trash", "Delete"]);
    send(bus, a, &m.subject, &body, actions)
}
fn send(bus: &Connection, a: &Account, title: &str, body: &str, actions: Vec<&str>) -> zbus::Result<u32> {
    let mut hints: HashMap<&str, Value> = HashMap::new();
    if !actions.is_empty() { hints.insert("category", Value::from("email.arrived")); }
    hints.insert("desktop-entry", Value::from("vitreus-mail"));
    let r = bus.call_method(
        Some("org.freedesktop.Notifications"),
        "/org/freedesktop/Notifications",
        Some("org.freedesktop.Notifications"),
        "Notify",
        &(a.label.as_str(), 0u32, icon_for(a).as_str(), title, body, actions, hints, -1i32),
    )?;
    r.body().deserialize::<u32>()
}

/// A button that did not do its work (no network, the password refused, no Archive folder): said, since the inbox has already let go of
/// the notification it was pressed on.
fn say_failed(bus: &Connection, a: &Account, n: &Note, what: &str, why: &str) {
    let title = match what {
        "read" => "Could not mark it read",
        "archive" => "Could not archive it",
        "trash" => "Could not delete it",
        _ => "Could not do that",
    };
    let subject = if n.subject.is_empty() { "(a message)" } else { &n.subject };
    let _ = send(bus, a, title, &format!("{subject}\n\n{} is still in the inbox: {}", a.email, one_line(why)), vec![]);
}

// ── the notification server ──
/// Which notification server there is now: the bus's own id and the server's name on it, which no other ever gets. None while there is none.
fn server_now(bus: &Connection) -> Option<String> {
    let dbus = |method: &str, arg: Option<&str>| -> Option<String> {
        let r = match arg {
            Some(a) => bus.call_method(Some("org.freedesktop.DBus"), "/org/freedesktop/DBus", Some("org.freedesktop.DBus"), method, &(a,)),
            None => bus.call_method(Some("org.freedesktop.DBus"), "/org/freedesktop/DBus", Some("org.freedesktop.DBus"), method, &()),
        };
        r.ok()?.body().deserialize::<String>().ok()
    };
    let owner = dbus("GetNameOwner", Some("org.freedesktop.Notifications"))?;
    Some(format!("{} {owner}", dbus("GetId", None).unwrap_or_default()))
}

/// Nothing is announced before this: a notification server that has only just come up (Vitreus at login) puts away what it is sent in its
/// first ten seconds, as left over from before.
static QUIET_UNTIL: Mutex<Option<Instant>> = Mutex::new(None);
fn quiet_for(d: Duration) { *QUIET_UNTIL.lock().unwrap() = Some(Instant::now() + d); }
fn wait_quiet() {
    loop {
        let left = QUIET_UNTIL.lock().unwrap().map(|t| t.saturating_duration_since(Instant::now())).unwrap_or_default();
        if left.is_zero() { return; }
        thread::sleep(left);
    }
}
const SERVER_SETTLES: Duration = Duration::from_secs(12);

/// The notifications that are showing, kept in state.json as well (the watcher is started again by every add, remove and update).
type Notes = Mutex<HashMap<u32, Note>>;
fn save_notes(notes: &HashMap<u32, Note>) {
    let mut list: Vec<Note> = notes.values().cloned().collect();
    list.sort_by_key(|n| n.id);
    update_state(|s| s.notes = list);
}

/// The bus has gone (the session ended, or its daemon was started again): nothing can be announced or pressed any more. Leaving with an
/// error has systemd start a new watcher, which waits for the new bus.
fn bus_lost(why: &str) -> ! {
    eprintln!("vitreus-mail: the session bus is gone ({why})");
    std::process::exit(1);
}

// ── watching ──
fn watch() -> ! {
    let accounts = load_accounts().accounts;
    if accounts.is_empty() {
        eprintln!("vitreus-mail: no accounts (vitreus-mail add)");
        // (stay up, quietly: systemd would only start it again)
        loop { thread::sleep(Duration::from_secs(3600)); }
    }
    let accounts = Arc::new(accounts);
    let bus = loop {
        match Connection::session() {
            Ok(c) => break c,
            Err(e) => { eprintln!("vitreus-mail: no session bus yet: {e}"); thread::sleep(Duration::from_secs(5)); }
        }
    };

    // The notification server's comings and goings, listened for before it is looked for (so none is missed). With a new one the notes
    // are dropped: its ids start again, and an old one would be another notification's, acted on the wrong message.
    let notes: Arc<Notes> = Arc::default();
    {
        let (bus, notes) = (bus.clone(), notes.clone());
        let rule = MatchRule::builder()
            .msg_type(zbus::message::Type::Signal)
            .sender("org.freedesktop.DBus").unwrap()
            .interface("org.freedesktop.DBus").unwrap()
            .member("NameOwnerChanged").unwrap()
            .arg(0, "org.freedesktop.Notifications").unwrap()
            .build();
        let iter = MessageIterator::for_match_rule(rule, &bus, None).unwrap_or_else(|e| bus_lost(&e.to_string()));
        thread::spawn(move || {
            for msg in iter {
                let Ok(msg) = msg else { bus_lost("reading it failed") };
                let Ok((_, _, new)) = msg.body().deserialize::<(String, String, String)>() else { continue };
                if !new.is_empty() { quiet_for(SERVER_SETTLES); }
                let server = if new.is_empty() { String::new() } else { server_now(&bus).unwrap_or_default() };
                let mut notes = notes.lock().unwrap();
                notes.clear();
                update_state(|s| { s.server = server; s.notes.clear(); });
            }
            bus_lost("it closed");
        });
    }

    // At login this can be up before any notification server is: wait for one, and let it settle. One this watcher has announced to
    // before (it was only started again) needs no wait, and the notes from then are still good.
    let mut said = false;
    let server = loop {
        if let Some(s) = server_now(&bus) { break s; }
        if !said { eprintln!("vitreus-mail: no notification server yet, waiting for one"); said = true; }
        thread::sleep(Duration::from_secs(2));
    };
    {
        let st = load_state();
        if st.server != server && QUIET_UNTIL.lock().unwrap().is_none() { quiet_for(SERVER_SETTLES); }
        let kept = kept_notes(&st, &server, &accounts);
        let mut notes = notes.lock().unwrap();
        // (a server that came up meanwhile has already been written down, by the listener above)
        if server_now(&bus).as_deref() == Some(server.as_str()) {
            *notes = kept.iter().map(|n| (n.id, n.clone())).collect();
            update_state(|s| {
                s.marks.retain(|email, _| accounts.iter().any(|a| &a.email == email));
                s.server = server;
                s.notes = kept;
            });
        }
    }

    // The buttons: the notification server says which was pressed on which; a closed one is forgotten.
    {
        let (bus, notes, accounts) = (bus.clone(), notes.clone(), accounts.clone());
        let rule = MatchRule::builder().msg_type(zbus::message::Type::Signal).interface("org.freedesktop.Notifications").unwrap().build();
        let iter = MessageIterator::for_match_rule(rule, &bus, None).unwrap_or_else(|e| bus_lost(&e.to_string()));
        thread::spawn(move || {
            let take = |id: u32| {
                let mut notes = notes.lock().unwrap();
                let n = notes.remove(&id);
                if n.is_some() { save_notes(&notes); }
                n
            };
            for msg in iter {
                let Ok(msg) = msg else { bus_lost("reading it failed") };
                let h = msg.header();
                match h.member().map(|m| m.as_str()) {
                    Some("ActionInvoked") => {
                        let Ok((id, key)) = msg.body().deserialize::<(u32, String)>() else { continue };
                        let Some(n) = take(id) else { continue };
                        let Some(a) = accounts.iter().find(|a| a.email == n.email).cloned() else { continue };
                        let bus = bus.clone();
                        thread::spawn(move || {
                            if let Err(e) = act(&a, &n, &key) {
                                eprintln!("vitreus-mail: {key} on {} failed: {e}", a.email);
                                say_failed(&bus, &a, &n, &key, &e);
                            }
                        });
                    }
                    Some("NotificationClosed") => {
                        if let Ok((id, _)) = msg.body().deserialize::<(u32, u32)>() { take(id); }
                    }
                    _ => {}
                }
            }
            bus_lost("it closed");
        });
    }

    for a in accounts.iter() {
        let (a, bus, notes) = (a.clone(), bus.clone(), notes.clone());
        thread::spawn(move || {
            let mut wait = 10;
            loop {
                // A connection that got as far as waiting for mail (or lasted a minute) was a good one: what follows it is a first try
                // again, not one more of a run of failures (which would leave every later drop waiting five minutes).
                let (began, mut idled) = (Instant::now(), false);
                let e = match watch_one(&a, &bus, &notes, &mut idled) { Err(e) => e, Ok(never) => match never {} };
                if idled || began.elapsed() > Duration::from_secs(60) { wait = 10; }
                eprintln!("vitreus-mail: {}: {e} (again in {wait} s)", a.email);
                thread::sleep(Duration::from_secs(wait));
                wait = (wait * 2).min(300);
            }
        });
    }
    loop { thread::sleep(Duration::from_secs(3600)); }
}

/// Each of these UIDs that is still unread, as a notification, oldest first. `done` is the last one that was shown: when the notification
/// server does not take one, the rest is left for the next try and nothing past `done` may be counted as announced.
fn announce(s: &mut Session, a: &Account, bus: &Connection, notes: &Notes, validity: u32, uids: &[u32], done: &mut Option<u32>) -> Result<(), String> {
    if uids.is_empty() { return Ok(()); }
    let set = uids.iter().map(|u| u.to_string()).collect::<Vec<_>>().join(",");
    let fetched = s.uid_fetch(&set, "(UID FLAGS BODY.PEEK[]<0.262144>)").map_err(imap_err)?;
    let mut mails: Vec<Mail> = fetched
        .iter()
        .filter(|f| !f.flags().iter().any(|x| matches!(x, imap::types::Flag::Seen)))
        .filter_map(|f| Some(read_mail(f.uid?, f.body().unwrap_or_default())))
        .collect();
    mails.sort_by_key(|m| m.uid);
    wait_quiet();
    for mail in mails {
        let id = notify(bus, a, &mail).map_err(|e| format!("could not notify: {e}"))?;
        let mut notes = notes.lock().unwrap();
        notes.insert(id, Note { id, email: a.email.clone(), uid: mail.uid, validity, msgid: mail.msgid, subject: mail.subject });
        save_notes(&notes);
        *done = Some(mail.uid);
    }
    Ok(())
}

/// One account: connect, catch up, then IDLE and announce what comes, until the connection drops (it only ever ends with why).
/// `idled` is set once it has got as far as waiting for mail.
fn watch_one(a: &Account, bus: &Connection, notes: &Notes, idled: &mut bool) -> Result<std::convert::Infallible, String> {
    let mut s = login(a)?;
    let mb = s.select("INBOX").map_err(imap_err)?;
    let validity = mb.uid_validity.unwrap_or(0);
    // the newest UID there is (UIDNEXT, or the last message's)
    let top = match mb.uid_next {
        Some(n) => n.saturating_sub(1),
        None if mb.exists > 0 => s.fetch(mb.exists.to_string(), "UID").map_err(imap_err)?.iter().filter_map(|f| f.uid).max().unwrap_or(0),
        None => 0,
    };
    let mut mark = match load_state().marks.get(&a.email) {
        Some(m) if m.validity == validity => *m,
        _ => {
            // The first time (or the server renumbered it): what is unread now, the ten newest. `UNSEEN` on its own: Gmail answers it at once,
            // where `UID 1:* UNSEEN` over a big mailbox took it minutes.
            let mut unread: Vec<u32> = s.uid_search("UNSEEN").map_err(imap_err)?.into_iter().collect();
            unread.sort_unstable();
            if unread.len() > 10 { unread.drain(..unread.len() - 10); }
            let mut done = None;
            let r = announce(&mut s, a, bus, notes, validity, &unread, &mut done);
            // (not all of them shown: those that were are not shown twice, and the rest come next time as mail since the last of them)
            if let (Err(_), Some(last)) = (&r, done) { save_mark(&a.email, Mark { validity, last }); }
            r?;
            Mark { validity, last: top.max(unread.last().copied().unwrap_or(0)) }
        }
    };
    save_mark(&a.email, mark);
    eprintln!("vitreus-mail: {} connected, watching INBOX", a.email);
    loop {
        // what came since the last one seen (only those UIDs are asked about), the ten newest of them that are still unread
        let mut uids: Vec<u32> = s.uid_search(format!("UID {}:*", mark.last + 1)).map_err(imap_err)?.into_iter().filter(|u| *u > mark.last).collect();
        uids.sort_unstable();
        if let Some(&n) = uids.last() {
            if uids.len() > 10 { uids.drain(..uids.len() - 10); }
            let mut done = None;
            let r = announce(&mut s, a, bus, notes, validity, &uids, &mut done);
            // the mark only moves past mail that was shown: one the notification server did not take is asked about again
            mark.last = if r.is_ok() { n } else { done.unwrap_or(mark.last) };
            save_mark(&a.email, mark);
            r?;
        }
        // Until the mailbox changes. The IDLE is renewed every nine minutes (the RFC allows 29): the renewal has to be answered, which
        // is what finds out a connection that died without a word. (While it idles the read waits that long; `Wire` puts the short
        // wait back after.)
        let mut idle = s.idle().map_err(imap_err)?;
        idle.set_keepalive(IDLE_RENEW);
        *idled = true;
        idle.wait_keepalive().map_err(imap_err)?;
    }
}

// ── adding an account ──
fn provider(email: &str) -> Option<(&'static str, &'static str, &'static str)> {
    let domain = email.rsplit('@').next()?.to_ascii_lowercase();
    Some(match domain.as_str() {
        "gmail.com" | "googlemail.com" => ("imap.gmail.com", "Gmail", "gmail"),
        "icloud.com" | "me.com" | "mac.com" => ("imap.mail.me.com", "iCloud Mail", "https://www.icloud.com/mail"),
        "yahoo.com" | "ymail.com" | "rocketmail.com" => ("imap.mail.yahoo.com", "Yahoo Mail", "https://mail.yahoo.com"),
        "fastmail.com" | "fastmail.fm" => ("imap.fastmail.com", "Fastmail", "https://app.fastmail.com"),
        "aol.com" => ("imap.aol.com", "AOL Mail", "https://mail.aol.com"),
        "gmx.com" | "gmx.net" => ("imap.gmx.com", "GMX Mail", "https://www.gmx.com"),
        "zoho.com" => ("imap.zoho.com", "Zoho Mail", "https://mail.zoho.com"),
        "mailbox.org" => ("imap.mailbox.org", "mailbox.org", "https://office.mailbox.org"),
        "outlook.com" | "hotmail.com" | "live.com" | "msn.com" => return None,
        "proton.me" | "protonmail.com" | "pm.me" => return None,
        _ => ("", "", ""),
    })
}

fn ask(q: &str) -> String {
    print!("{q}");
    let _ = io::stdout().flush();
    let mut s = String::new();
    let _ = io::stdin().lock().read_line(&mut s);
    s.trim().to_owned()
}

fn add(email: Option<String>) -> i32 {
    let email = email.unwrap_or_else(|| ask("Email address: "));
    if !email.contains('@') { eprintln!("That is not an email address."); return 1; }
    let domain = email.rsplit('@').next().unwrap_or("").to_ascii_lowercase();
    let (host, label, web) = match provider(&email) {
        None if domain.starts_with("proton") || domain == "pm.me" => {
            eprintln!("Proton Mail has no IMAP of its own: run Proton Mail Bridge, then add the account with the host and port it shows\n(vitreus-mail add, then edit ~/.config/vitreus-mail/accounts.toml: host = \"127.0.0.1\", port = 1143 is STARTTLS and not supported yet).");
            return 1;
        }
        None => {
            eprintln!("Outlook, Hotmail and Live accounts only sign in with Microsoft's OAuth now, which vitreus-mail does not do yet.");
            return 1;
        }
        Some(("", _, _)) => {
            let h = ask("IMAP server (for example imap.example.com): ");
            (h.leak() as &str, "Mail", "")
        }
        Some(p) => p,
    };
    if host.ends_with("gmail.com") {
        println!("Gmail needs an app password (Google account > Security > 2-Step Verification > App passwords).");
        println!("Make one called \"Vitreus\" at https://myaccount.google.com/apppasswords and type it below (the spaces do not matter).");
    } else if label == "iCloud Mail" || label == "Yahoo Mail" || label == "AOL Mail" {
        println!("{label} needs an app-specific password, made in your account's security settings.");
    }
    let mut pass = ask_secret("Password: ");
    if host.ends_with("gmail.com") { pass.retain(|c| c != ' '); }      // Google shows app passwords in groups of four
    if pass.is_empty() { eprintln!("No password given."); return 1; }
    let acct = Account { email: email.clone(), host: host.to_owned(), port: 993, label: label.to_owned(), web: web.to_owned(), user: String::new() };
    print!("Checking {email} on {host}… ");
    let _ = io::stdout().flush();
    match check_and_save(acct, &pass) {
        Ok((n, kept)) => {
            println!("it logs in ({n} in the inbox). The password is kept in {kept}.");
            if switch_on() { println!("Saved. New mail from {email} now shows in Vitreus's Notifications tab."); }
            else { println!("Saved. Start the watcher with:  vitreus-mail watch  (or install Vitreus's user service: systemctl --user enable --now vitreus-mail)"); }
            0
        }
        Err(e) => { println!("\n{e}"); println!("Not saved. Check the password and try again."); 1 }
    }
}

/// Logs in with the password given, and only then stores it and saves the account: a mistyped one for an account that is already there
/// leaves the one that works alone. Two accounts of the same kind are told apart by their address. Answers how many are in the inbox and
/// where the password is kept.
fn check_and_save(acct: Account, pass: &str) -> Result<(u32, &'static str), String> {
    let n = login_with(&acct, pass).and_then(|mut s| { let r = s.select("INBOX").map(|m| m.exists).map_err(imap_err); let _ = s.logout(); r })?;
    let kept = store_password(&acct.email, pass).map_err(|e| format!("Could not store the password: {e}"))?;
    let mut all = load_accounts();
    all.accounts.retain(|a| !a.email.eq_ignore_ascii_case(&acct.email));
    let mut acct = acct;
    if all.accounts.iter().any(|a| a.label == acct.label) {
        for a in all.accounts.iter_mut().filter(|a| a.label == acct.label) { a.label = a.email.clone(); }
        acct.label = acct.email.clone();
    }
    all.accounts.push(acct);
    save_accounts(&all).map_err(|e| format!("could not save {}: {e}", config_path().display()))?;
    Ok((n, kept))
}

/// The watcher: switched on (an install leaves it off until there is an account) and started again, so it reads the list.
fn switch_on() -> bool {
    let sc = |args: &[&str]| Command::new("systemctl").args(args).stdout(Stdio::null()).stderr(Stdio::null()).status().map(|s| s.success()).unwrap_or(false);
    sc(&["--user", "enable", "vitreus-mail.service"]) && sc(&["--user", "restart", "vitreus-mail.service"])
}

/// `add --stdin EMAIL`: what Settings > Notifications runs. The password comes on the input (never in the arguments, which other users can
/// see), and the answer is one line: `ok <label>` or `error <why>`.
fn add_stdin(email: &str) -> i32 {
    let fail = |why: &str| { println!("error {why}"); 1 };
    if !email.contains('@') { return fail("That is not an email address."); }
    let (host, label, web) = match provider(email) {
        None => return fail("Outlook and Proton accounts cannot be added yet (Outlook signs in only with Microsoft's OAuth; Proton needs its Bridge)."),
        Some(("", _, _)) => return fail("Vitreus does not know this provider's mail server: add it from a terminal with  vitreus-mail add"),
        Some(p) => p,
    };
    let mut pass = String::new();
    let _ = io::stdin().lock().read_line(&mut pass);
    let mut pass = pass.trim_end_matches(['\n', '\r']).to_owned();
    if host.ends_with("gmail.com") { pass.retain(|c| c != ' '); }
    if pass.is_empty() { return fail("Type the password first."); }
    // Settings waits for the one line: whatever the network does, it comes (each step has its own wait, but they add up).
    thread::spawn(|| {
        thread::sleep(Duration::from_secs(90));
        println!("error The mail server did not answer in time: try again.");
        std::process::exit(1);
    });
    let acct = Account { email: email.to_owned(), host: host.to_owned(), port: 993, label: label.to_owned(), web: web.to_owned(), user: String::new() };
    match check_and_save(acct, &pass) {
        Ok(_) => { switch_on(); println!("ok {label}"); 0 }
        Err(e) => {
            if e.contains("login refused") && host.ends_with("gmail.com") { fail("Gmail refused it: use an app password (myaccount.google.com/apppasswords), not your Google password.") }
            else if e.contains("login refused") { fail("The server refused the password (it may need an app password).") }
            else { fail(&e) }
        }
    }
}

fn main() {
    let args: Vec<String> = std::env::args().skip(1).collect();
    let code = match args.first().map(|s| s.as_str()) {
        Some("add") if args.get(1).map(|s| s.as_str()) == Some("--stdin") => match args.get(2) { Some(e) => add_stdin(e), None => { eprintln!("vitreus-mail add --stdin EMAIL"); 2 } },
        Some("add") => add(args.get(1).cloned()),
        Some("list") if args.get(1).map(|s| s.as_str()) == Some("--json") => {
            let all: Vec<serde_json::Value> = load_accounts().accounts.iter().map(|a| serde_json::json!({ "email": a.email, "label": a.label, "host": a.host })).collect();
            println!("{}", serde_json::Value::Array(all));
            0
        }
        Some("list") => {
            for a in load_accounts().accounts { println!("{}  ({}, {})", a.email, a.label, a.host); }
            0
        }
        Some("remove") => {
            let Some(email) = args.get(1) else { eprintln!("vitreus-mail remove EMAIL"); std::process::exit(2) };
            let mut all = load_accounts();
            let n = all.accounts.len();
            all.accounts.retain(|a| !a.email.eq_ignore_ascii_case(email));
            forget_password(email);
            if save_accounts(&all).is_err() || all.accounts.len() == n { eprintln!("No account {email}."); 1 } else {
                // the watcher reads the list again (and stops, quietly, when none is left)
                let _ = Command::new("systemctl").args(["--user", "try-restart", "vitreus-mail.service"]).stdout(Stdio::null()).stderr(Stdio::null()).status();
                // and where it had got to is forgotten (after the watcher that could still write it is gone): added again, it starts afresh
                update_state(|s| {
                    s.marks.retain(|e, _| !e.eq_ignore_ascii_case(email));
                    s.notes.retain(|n| !n.email.eq_ignore_ascii_case(email));
                });
                println!("Removed {email}.");
                0
            }
        }
        Some("test") => {
            let mut code = 0;
            for a in load_accounts().accounts {
                match login(&a).and_then(|mut s| { let r = s.select("INBOX").map_err(|e| e.to_string()).and_then(|_| s.search("UNSEEN").map_err(|e| e.to_string())); let _ = s.logout(); r }) {
                    Ok(u) => println!("{}: ok, {} unread", a.email, u.len()),
                    Err(e) => { println!("{}: {e}", a.email); code = 1; }
                }
            }
            code
        }
        Some("watch") => watch(),
        Some("demo") => {
            // (for testing: one made-up message as a notification, and which button was pressed; no account is touched)
            let a = Account { email: "demo@gmail.com".into(), host: "imap.gmail.com".into(), port: 993, label: "Gmail".into(), web: "gmail".into(), user: String::new() };
            let m = Mail { uid: 1, msgid: "<demo@example.com>".into(), from: "Google".into(), subject: "Security alert".into(), text: "Google\n\nA new sign-in on Linux laptop.\n\nIf this was you, you don't need to do anything.".into() };
            let bus = Connection::session().expect("session bus");
            let id = notify(&bus, &a, &m).expect("Notify");
            println!("notified: {id}");
            let rule = MatchRule::builder().msg_type(zbus::message::Type::Signal).interface("org.freedesktop.Notifications").unwrap().build();
            for msg in MessageIterator::for_match_rule(rule, &bus, None).expect("listen").flatten() {
                if msg.header().member().map(|m| m.as_str()) == Some("ActionInvoked") {
                    if let Ok((nid, key)) = msg.body().deserialize::<(u32, String)>() { if nid == id { println!("pressed: {key}"); break; } }
                }
            }
            0
        }
        Some("parse") => {
            // (for testing: read a message from a file and show what the notification would say)
            let raw = std::fs::read(args.get(1).expect("vitreus-mail parse FILE")).expect("read");
            let m = read_mail(0, &raw);
            println!("from: {}\nsubject: {}\nid: {}\n---\n{}", m.from, m.subject, m.msgid, m.text);
            0
        }
        _ => {
            eprintln!("vitreus-mail add [EMAIL] | list | remove EMAIL | test | watch");
            2
        }
    };
    std::process::exit(code);
}

#[cfg(test)]
mod tests {
    use super::*;

    fn acct(email: &str) -> Account {
        Account { email: email.into(), host: "imap.example.com".into(), port: 993, label: "Mail".into(), web: String::new(), user: String::new() }
    }
    fn note(id: u32, email: &str) -> Note {
        Note { id, email: email.into(), uid: 40 + id, validity: 7, msgid: format!("<{id}@example.com>"), subject: "Hello".into() }
    }

    #[test]
    fn socket_has_its_waits() {
        let l = std::net::TcpListener::bind("127.0.0.1:0").unwrap();
        let tcp = connect("127.0.0.1", l.local_addr().unwrap().port()).unwrap();
        assert_eq!(tcp.read_timeout().unwrap(), Some(ANSWER_WAIT));
        assert_eq!(tcp.write_timeout().unwrap(), Some(ANSWER_WAIT));
        let sock = socket2::SockRef::from(&tcp);
        assert!(sock.keepalive().unwrap());
        assert_eq!(sock.tcp_user_timeout().unwrap(), Some(Duration::from_secs(90)));
        // nothing listens here: said, and at once
        drop(l);
        assert!(connect("127.0.0.1", 1).is_err());
    }

    #[test]
    fn header_is_not_head() {
        assert_eq!(squeeze(&strip_html("<html><body><header>Top</header><p>Hello there</p></body></html>")), "Top\nHello there");
        assert_eq!(squeeze(&strip_html("<HEAD><title>t</title></HEAD><body>Body</body>")), "Body");
        assert_eq!(squeeze(&strip_html("<head lang=\"en\"><title>t</title></head>Body")), "Body");
        assert_eq!(squeeze(&strip_html("<style type=\"text/css\">p { color: red }</style><styled>Kept</styled>")), "Kept");
        assert_eq!(squeeze(&strip_html("a<!-- gone -->b<script>var x = 1 < 2;</script>c")), "abc");
    }

    #[test]
    fn entities() {
        assert_eq!(decode_entities("it&#8217;s &#x2019;here&#X2019; &amp; &lt;b&gt; &quot;q&quot; a&nbsp;b&#160;c &hellip;"), "it’s ’here’ & <b> \"q\" a b c …");
        // one that was written out stays written out, and what is not an entity is left alone
        assert_eq!(decode_entities("&amp;lt; &amp;#8217; AT&T &unknown; &#xZZ; &#0; & &"), "&lt; &#8217; AT&T &unknown; &#xZZ; &#0; & &");
        assert_eq!(decode_entities("ends with &"), "ends with &");
        assert_eq!(decode_entities("é&#233;ü&"), "ééü&");
    }

    #[test]
    fn control_characters() {
        assert_eq!(plain("a\0b\u{1b}[1mc\td\ne\r\u{7f}\u{85}"), "ab[1mc d\ne");
        assert_eq!(one_line(" Re:\tthe\0 plan\r\n  "), "Re: the plan");
        let m = read_mail(3, b"From: \"A\x01nn\" <ann@example.com>\r\nSubject: Hi\x07 there\r\nContent-Type: text/plain\r\n\r\nOne\x00 two\x0b\r\n\tthree\r\n");
        assert_eq!((m.from.as_str(), m.subject.as_str(), m.text.as_str()), ("Ann", "Hi there", "One two\nthree"));
        assert!(!format!("{}{}{}", m.from, m.subject, m.text).chars().any(|c| c.is_control() && c != '\n'));
    }

    #[test]
    fn html_only_message_with_a_header_tag() {
        let m = read_mail(1, b"From: Shop <shop@example.com>\r\nSubject: Your order\r\nContent-Type: text/html; charset=utf-8\r\n\r\n<html><head><style>p{}</style></head><body><header><h1>Shop</h1></header><p>It&#8217;s on its way.</p></body></html>\r\n");
        assert_eq!(m.text, "Shop\nIt’s on its way.");
    }

    #[test]
    fn state_round_trip() {
        let mut st = State::default();
        st.marks.insert("a@example.com".into(), Mark { validity: 2, last: 26533 });
        st.server = "busid :1.42".into();
        st.notes = vec![note(5, "a@example.com"), note(6, "b@example.com")];
        let back = parse_state(&serde_json::to_string_pretty(&st).unwrap());
        assert_eq!(back.notes, st.notes);
        assert_eq!(back.server, st.server);
        assert_eq!((back.marks["a@example.com"].validity, back.marks["a@example.com"].last), (2, 26533));
    }

    #[test]
    fn state_as_it_was_written_before() {
        let st = parse_state("{\n  \"a@example.com\": {\n    \"validity\": 2,\n    \"last\": 26533\n  }\n}");
        assert_eq!(st.marks["a@example.com"].last, 26533);
        assert!(st.notes.is_empty() && st.server.is_empty());
        assert!(parse_state("not json").marks.is_empty());
        assert!(parse_state("{}").marks.is_empty());
    }

    #[test]
    fn notes_kept_from_the_last_run() {
        let st = State { marks: HashMap::new(), server: "busid :1.42".into(), notes: vec![note(5, "a@example.com"), note(6, "gone@example.com")] };
        let accounts = [acct("a@example.com")];
        assert_eq!(kept_notes(&st, "busid :1.42", &accounts), vec![note(5, "a@example.com")]);
        // another notification server: its ids are not ours
        assert!(kept_notes(&st, "busid :1.77", &accounts).is_empty());
        assert!(kept_notes(&st, "otherbus :1.42", &accounts).is_empty());
    }
}
