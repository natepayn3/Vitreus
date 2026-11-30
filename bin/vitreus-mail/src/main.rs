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

use native_tls::TlsConnector;
use serde::{Deserialize, Serialize};
use std::collections::HashMap;
use std::io::{self, BufRead, Write};
use std::net::TcpStream;
use std::path::PathBuf;
use std::process::{Command, Stdio};
use std::sync::{Arc, Mutex};
use std::thread;
use std::time::Duration;
use zbus::blocking::{Connection, MessageIterator};
use zbus::zvariant::Value;
use zbus::MatchRule;

type Session = imap::Session<native_tls::TlsStream<TcpStream>>;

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
fn load_state() -> HashMap<String, Mark> {
    std::fs::read_to_string(state_path()).ok().and_then(|s| serde_json::from_str(&s).ok()).unwrap_or_default()
}
fn save_mark(email: &str, m: Mark) {
    static LOCK: Mutex<()> = Mutex::new(());
    let _g = LOCK.lock().unwrap();
    let mut all = load_state();
    all.insert(email.to_owned(), m);
    let p = state_path();
    let _ = std::fs::create_dir_all(p.parent().unwrap());
    let tmp = p.with_extension("tmp");
    if std::fs::write(&tmp, serde_json::to_string_pretty(&all).unwrap_or_default()).is_ok() {
        let _ = std::fs::rename(tmp, p);
    }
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
    if keyring_up() {
        let mut c = Command::new("secret-tool")
            .args(["store", "--label", &format!("Vitreus Mail: {email}"), "service", "vitreus-mail", "account", email])
            .stdin(Stdio::piped())
            .spawn()
            .map_err(|e| e.to_string())?;
        let _ = c.stdin.take().unwrap().write_all(pass.as_bytes());
        if c.wait().map(|s| s.success()).unwrap_or(false) { return Ok("the keyring"); }
    }
    let mut all = file_passwords();
    all.insert(email.to_owned(), pass.to_owned());
    write_file_passwords(&all).map_err(|e| e.to_string())?;
    Ok("a file only you can read (no keyring is running)")
}
fn forget_password(email: &str) {
    let _ = Command::new("secret-tool").args(["clear", "service", "vitreus-mail", "account", email]).stderr(Stdio::null()).status();
    let mut all = file_passwords();
    if all.remove(email).is_some() { let _ = write_file_passwords(&all); }
}

// ── IMAP ──
fn login(a: &Account) -> Result<Session, String> {
    let pass = password(&a.email).ok_or_else(|| format!("no password for {} (vitreus-mail add {})", a.email, a.email))?;
    let tls = TlsConnector::new().map_err(|e| e.to_string())?;
    let client = imap::connect((a.host.as_str(), a.port), &a.host, &tls).map_err(|e| format!("{}: {e}", a.host))?;
    let user = if a.user.is_empty() { &a.email } else { &a.user };
    let mut s = client.login(user, &pass).map_err(|(e, _)| format!("login refused for {}: {e}", a.email))?;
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
        s.expunge().map(|_| ()).map_err(|e| e.to_string())
    }
}

/// One of a notification's buttons, done on a connection of its own (the watcher's is busy idling).
fn act(a: &Account, uid: u32, msgid: &str, what: &str) -> Result<(), String> {
    if what == "default" {
        open(a, msgid);
        return Ok(());
    }
    let mut s = login(a)?;
    s.select("INBOX").map_err(|e| e.to_string())?;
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
        "" => "mailto:".to_owned(),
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
    let text: String = squeeze(&text).chars().take(1500).collect();
    Mail { uid, msgid, from, subject: if subject.trim().is_empty() { "(no subject)".into() } else { subject.trim().to_owned() }, text }
}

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
                if rest.starts_with(open) {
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
    for (e, c) in [("&nbsp;", " "), ("&amp;", "&"), ("&lt;", "<"), ("&gt;", ">"), ("&quot;", "\""), ("&#39;", "'"), ("&apos;", "'"), ("&zwnj;", ""), ("&#8203;", ""), ("&rsquo;", "’"), ("&lsquo;", "‘"), ("&rdquo;", "”"), ("&ldquo;", "“"), ("&mdash;", "—"), ("&ndash;", "–"), ("&hellip;", "…")] {
        out = out.replace(e, c);
    }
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
struct Note {
    acct: usize,
    uid: u32,
    msgid: String,
}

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
    let body = if m.text.is_empty() { m.from.clone() } else { format!("{}\n\n{}", m.from, m.text) };
    let mut actions = vec![];
    actions.extend(["default", "Open"]);
    actions.extend(["read", "Mark read", "archive", "Archive", "trash", "Delete"]);
    let mut hints: HashMap<&str, Value> = HashMap::new();
    hints.insert("category", Value::from("email.arrived"));
    hints.insert("desktop-entry", Value::from("vitreus-mail"));
    let r = bus.call_method(
        Some("org.freedesktop.Notifications"),
        "/org/freedesktop/Notifications",
        Some("org.freedesktop.Notifications"),
        "Notify",
        &(a.label.as_str(), 0u32, icon_for(a).as_str(), m.subject.as_str(), body.as_str(), actions, hints, -1i32),
    )?;
    r.body().deserialize::<u32>()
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
    let notes: Arc<Mutex<HashMap<u32, Note>>> = Arc::default();
    let bus = loop {
        match Connection::session() {
            Ok(c) => break c,
            Err(e) => { eprintln!("vitreus-mail: no session bus yet: {e}"); thread::sleep(Duration::from_secs(5)); }
        }
    };

    // The buttons: the notification server says which was pressed on which; a closed one is forgotten.
    {
        let (bus, notes, accounts) = (bus.clone(), notes.clone(), accounts.clone());
        thread::spawn(move || {
            let rule = MatchRule::builder().msg_type(zbus::message::Type::Signal).interface("org.freedesktop.Notifications").unwrap().build();
            let Ok(iter) = MessageIterator::for_match_rule(rule, &bus, None) else { eprintln!("vitreus-mail: cannot listen for the buttons"); return };
            for msg in iter.flatten() {
                let h = msg.header();
                match h.member().map(|m| m.as_str()) {
                    Some("ActionInvoked") => {
                        let Ok((id, key)) = msg.body().deserialize::<(u32, String)>() else { continue };
                        let note = notes.lock().unwrap().remove(&id);
                        if let Some(n) = note {
                            let a = accounts[n.acct].clone();
                            thread::spawn(move || {
                                if let Err(e) = act(&a, n.uid, &n.msgid, &key) { eprintln!("vitreus-mail: {key} on {} failed: {e}", a.email); }
                            });
                        }
                    }
                    Some("NotificationClosed") => {
                        if let Ok((id, _)) = msg.body().deserialize::<(u32, u32)>() { notes.lock().unwrap().remove(&id); }
                    }
                    _ => {}
                }
            }
        });
    }

    for (i, a) in accounts.iter().enumerate() {
        let (a, bus, notes) = (a.clone(), bus.clone(), notes.clone());
        thread::spawn(move || {
            let mut wait = 10;
            loop {
                match watch_one(i, &a, &bus, &notes) {
                    Ok(()) => wait = 10,
                    Err(e) => {
                        eprintln!("vitreus-mail: {}: {e} (again in {wait} s)", a.email);
                        thread::sleep(Duration::from_secs(wait));
                        wait = (wait * 2).min(300);
                    }
                }
            }
        });
    }
    loop { thread::sleep(Duration::from_secs(3600)); }
}

/// Each of these UIDs that is still unread, as a notification.
fn announce(s: &mut Session, i: usize, a: &Account, bus: &Connection, notes: &Mutex<HashMap<u32, Note>>, uids: &[u32]) -> Result<(), String> {
    if uids.is_empty() { return Ok(()); }
    let set = uids.iter().map(|u| u.to_string()).collect::<Vec<_>>().join(",");
    let fetched = s.uid_fetch(&set, "(UID FLAGS BODY.PEEK[]<0.262144>)").map_err(|e| e.to_string())?;
    let mut mails: Vec<Mail> = fetched
        .iter()
        .filter(|f| !f.flags().iter().any(|x| matches!(x, imap::types::Flag::Seen)))
        .filter_map(|f| Some(read_mail(f.uid?, f.body().unwrap_or_default())))
        .collect();
    mails.sort_by_key(|m| m.uid);
    for mail in mails {
        match notify(bus, a, &mail) {
            Ok(id) => { notes.lock().unwrap().insert(id, Note { acct: i, uid: mail.uid, msgid: mail.msgid.clone() }); }
            Err(e) => eprintln!("vitreus-mail: could not notify: {e}"),
        }
    }
    Ok(())
}

/// One account: connect, catch up, then IDLE and announce what comes, until the connection drops.
fn watch_one(i: usize, a: &Account, bus: &Connection, notes: &Mutex<HashMap<u32, Note>>) -> Result<(), String> {
    let mut s = login(a)?;
    let mb = s.select("INBOX").map_err(|e| e.to_string())?;
    let validity = mb.uid_validity.unwrap_or(0);
    // the newest UID there is (UIDNEXT, or the last message's)
    let top = match mb.uid_next {
        Some(n) => n.saturating_sub(1),
        None if mb.exists > 0 => s.fetch(mb.exists.to_string(), "UID").map_err(|e| e.to_string())?.iter().filter_map(|f| f.uid).max().unwrap_or(0),
        None => 0,
    };
    let first = !matches!(load_state().get(&a.email), Some(m) if m.validity == validity);
    let mut mark = if first {
        // The first time (or the server renumbered it): what is unread now, the ten newest. `UNSEEN` on its own: Gmail answers it at once,
        // where `UID 1:* UNSEEN` over a big mailbox took it minutes.
        let mut unread: Vec<u32> = s.uid_search("UNSEEN").map_err(|e| e.to_string())?.into_iter().collect();
        unread.sort_unstable();
        if unread.len() > 10 { unread.drain(..unread.len() - 10); }
        announce(&mut s, i, a, bus, notes, &unread)?;
        Mark { validity, last: top.max(unread.last().copied().unwrap_or(0)) }
    } else {
        *load_state().get(&a.email).unwrap()
    };
    save_mark(&a.email, mark);
    eprintln!("vitreus-mail: {} connected, watching INBOX", a.email);
    loop {
        // what came since the last one seen (only those UIDs are asked about), the ten newest of them that are still unread
        let mut uids: Vec<u32> = s.uid_search(format!("UID {}:*", mark.last + 1)).map_err(|e| e.to_string())?.into_iter().filter(|u| *u > mark.last).collect();
        uids.sort_unstable();
        if let Some(&n) = uids.last() {
            if uids.len() > 10 { uids.drain(..uids.len() - 10); }
            announce(&mut s, i, a, bus, notes, &uids)?;
            mark.last = n;
            save_mark(&a.email, mark);
        }
        // until the mailbox changes (renewed every 20 minutes, under the 29 the RFC allows)
        let mut idle = s.idle().map_err(|e| e.to_string())?;
        idle.set_keepalive(Duration::from_secs(20 * 60));
        idle.wait_keepalive().map_err(|e| e.to_string())?;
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
    let kept = match store_password(&email, &pass) {
        Ok(w) => w,
        Err(e) => { eprintln!("Could not store the password: {e}"); return 1; }
    };
    let acct = Account { email: email.clone(), host: host.to_owned(), port: 993, label: label.to_owned(), web: web.to_owned(), user: String::new() };
    print!("Checking {email} on {host}… ");
    let _ = io::stdout().flush();
    match check_and_save(acct) {
        Ok(n) => {
            println!("it logs in ({n} in the inbox). The password is kept in {kept}.");
            if switch_on() { println!("Saved. New mail from {email} now shows in Vitreus's Notifications tab."); }
            else { println!("Saved. Start the watcher with:  vitreus-mail watch  (or install Vitreus's user service: systemctl --user enable --now vitreus-mail)"); }
            0
        }
        Err(e) => { println!("\n{e}"); println!("Not saved. Check the password and try again."); forget_password(&email); 1 }
    }
}

/// Logs in (the password is already stored), and only then saves the account; two of the same kind are told apart by their address.
fn check_and_save(acct: Account) -> Result<u32, String> {
    let n = login(&acct).and_then(|mut s| { let r = s.select("INBOX").map(|m| m.exists).map_err(|e| e.to_string()); let _ = s.logout(); r })?;
    let mut all = load_accounts();
    all.accounts.retain(|a| !a.email.eq_ignore_ascii_case(&acct.email));
    let mut acct = acct;
    if all.accounts.iter().any(|a| a.label == acct.label) {
        for a in all.accounts.iter_mut().filter(|a| a.label == acct.label) { a.label = a.email.clone(); }
        acct.label = acct.email.clone();
    }
    all.accounts.push(acct);
    save_accounts(&all).map_err(|e| format!("could not save {}: {e}", config_path().display()))?;
    Ok(n)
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
    if let Err(e) = store_password(email, &pass) { return fail(&format!("Could not store the password: {e}")); }
    let acct = Account { email: email.to_owned(), host: host.to_owned(), port: 993, label: label.to_owned(), web: web.to_owned(), user: String::new() };
    match check_and_save(acct) {
        Ok(_) => { switch_on(); println!("ok {label}"); 0 }
        Err(e) => {
            forget_password(email);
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
            let m = Mail { uid: 1, msgid: "<demo@example.com>".into(), from: "Google".into(), subject: "Security alert".into(), text: "A new sign-in on Linux laptop.\n\nIf this was you, you don't need to do anything.".into() };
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
