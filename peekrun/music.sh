#!/bin/sh
# music.sh: gets Peek Run's music ready. bin/vitreus-peekrun runs it (in the background) each time the game is opened; it can be run by hand too,
# and says what it did.
#
# Each land has a song, named as the game names the land: songs/Meadow.ogg, Ice.ogg, Desert.ogg, Lava Cave.ogg, Neon City.ogg and The Barrens.ogg,
# which come with the game. Those are the music: nothing else is looked for.
#
# pleamar plays Ogg Vorbis and WAV, and only from the game's own folder; and an Ogg Vorbis takes half a second to unpack the first time it is
# played, in which the game stands still. So each song is turned into a WAV (about 10 MB a minute) in ~/.cache/pleamar/peekrun/music (once: again
# only if the song changes), which peekrun/music is a link to, and listed in music.json in the game's data folder
# (~/.local/share/pleamar/peekrun), which the game reads: { "volume": 0.55, "tracks": [ { "file", "name", "secs", "role", "fadein" } ] }. Without ffmpeg
# the songs are listed as they are (the game reads them all as it opens, so that it stands still then and not later).
#
# Each WAV is made to come in over a second and a half (`fadein` in the list says so): pleamar cannot turn one sound up or down while it plays,
# so that is how a song fades in without the game's other sounds going quiet with it.
here=$(cd "$(dirname "$0")" && pwd)
cache=${XDG_CACHE_HOME:-$HOME/.cache}/pleamar/peekrun/music
data=${XDG_DATA_HOME:-$HOME/.local/share}/pleamar/peekrun
say() { printf 'peek run · %s\n' "$*"; }
mkdir -p "$cache" "$data" || exit 1
chmod 700 "$data" 2> /dev/null
# the link the game plays through (left alone if something else is already there)
if [ -L "$here/music" ] || [ ! -e "$here/music" ]; then ln -sfn "$cache" "$here/music"; fi
tools=
command -v ffmpeg > /dev/null 2>&1 && command -v ffprobe > /dev/null 2>&1 && tools=1

fadein=1.5
vol=${PEEK_VOLUME:-0.55}             # how loud the music is next to the game's own sounds, 0 to 1 (a test's: $PEEK_VOLUME)
case $vol in '' | *[!0-9.]* | *.*.*) vol=0.55 ;; esac

# The land a file's name says, or nothing.
role_of() {
    case $(printf '%s' "$1" | tr 'A-Z' 'a-z' | tr -d ' _-') in
        meadow*) echo meadow ;;
        ice*) echo ice ;;
        desert*) echo desert ;;
        lavacave*) echo cave ;;
        neoncity*) echo city ;;
        thebarrens*) echo wasteland ;;
    esac
}
# The first song in a folder that is a land's: its path, or nothing.
song_for() {
    for f in "$1"/*; do
        [ -f "$f" ] || continue
        b=${f##*/}
        case $(printf '%s' "$b" | tr 'A-Z' 'a-z') in
            *.mp3 | *.flac | *.ogg | *.oga | *.opus | *.wav | *.m4a | *.aac | *.wma | *.aiff | *.aif | *.mp4 | *.webm | *.mka) ;;
            *) continue ;;
        esac
        if [ "$(role_of "${b%.*}")" = "$2" ]; then printf '%s' "$f"; return; fi
    done
}

# The list is written when every song is ready. Only the first time is it also written as each song comes, so the game has something to play
# meanwhile; after that never, or a game just opened would find a list of one song.
first=
[ -s "$data/music.json" ] || first=1
rows=
write_list() {
    printf '{ "volume": %s, "tracks": [%s\n] }\n' "$vol" "$rows" > "$data/music.json.new" && mv "$data/music.json.new" "$data/music.json"
}
keep=
n=0
for role in meadow ice desert cave city wasteland; do
    f=$(song_for "$here/songs" "$role")
    [ -n "$f" ] || continue
    base=${f##*/}
    name=${base%.*}
    file=
    secs=0
    faded=false
    if [ -n "$tools" ]; then
        key=$(printf 'in%s:%s:%s' "$fadein" "$base" "$(stat -c '%Y:%s' "$f")" | cksum | cut -d' ' -f1)
        out=$cache/$key.wav
        if [ ! -s "$out" ]; then
            say "getting «$name» ready"
            nice -n 15 ffmpeg -nostdin -loglevel error -y -i "$f" -vn -map_metadata -1 -af "afade=t=in:st=0:d=$fadein" -ac 2 -ar 44100 -c:a pcm_s16le "$cache/$key.part.wav" < /dev/null \
                && mv "$cache/$key.part.wav" "$out" || { rm -f "$cache/$key.part.wav"; out=; say "«$base» could not be read"; }
        fi
        if [ -n "$out" ]; then
            file=music/$key.wav
            faded=true
            keep="$keep $key.wav"
            secs=$(ffprobe -v error -show_entries format=duration -of csv=p=0 "$out" 2> /dev/null | tr -cd '0-9.')
        fi
    fi
    # as it is, if it could not be made ready
    [ -n "$file" ] || file=songs/$base
    # the names as JSON wants them: \ and " escaped, anything below a space left out
    jname=$(printf '%s' "$name" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g')
    jfile=$(printf '%s' "$file" | tr -d '\000-\037' | sed 's/\\/\\\\/g; s/"/\\"/g')
    [ -n "$rows" ] && rows="$rows,"
    rows="$rows
  { \"file\": \"$jfile\", \"name\": \"$jname\", \"secs\": ${secs:-0}, \"role\": \"$role\", \"fadein\": $faded }"
    n=$((n + 1))
    [ -n "$first" ] && write_list
done
write_list
# what is no longer among the songs goes
for old in "$cache"/*.ogg "$cache"/*.wav; do
    [ -f "$old" ] || continue
    case " $keep " in *" ${old##*/} "*) ;; *) rm -f "$old" ;; esac
done
if [ -z "$tools" ]; then say "$n songs listed as they are (ffmpeg would make them ready ahead of time)"; else say "$n songs ready"; fi
