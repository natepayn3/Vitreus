# Pleamar Themes: repaint the prompt when the add-on rewrites pleamar.omp.json.
#
# Source this from ~/.zshrc, after the oh-my-posh init line:
#
#     source ~/.config/pleamar/vitreus-addons/pleamar-themes/prompt/pleamar-prompt.zsh
#
# It watches a FIFO with `zle -F` (an event, no polling loop): the add-on
# writes bytes to the FIFO after rewriting the theme, the handler resets
# the prompt, and with `oh-my-posh enable reload` the prompt function re-reads
# the new colours. Nothing happens until the add-on writes, and shells that
# never source this file are untouched.

if [[ -n ${PLEAMAR_PROMPT_NUDGE_FD:-} ]]; then
    return 0
fi

_pleamar_nudge_fifo="${XDG_CACHE_HOME:-$HOME/.cache}/pleamar/prompt.fifo"
mkdir -p "${${_pleamar_nudge_fifo}%/*}" 2>/dev/null
[[ -p $_pleamar_nudge_fifo ]] || mkfifo "$_pleamar_nudge_fifo" 2>/dev/null || return 0

_pleamar_nudge_handler() {
    # Consume exactly one byte from the FIFO (not stdin): one byte per
    # shell, so a second shell waiting on the same FIFO still sees its
    # own byte and repaints too. Then re-run the prompt hooks:
    # `reset-prompt` alone only redraws the old prompt, while oh-my-posh
    # re-reads the theme file inside its precmd hook.
    read -u "$PLEAMAR_PROMPT_NUDGE_FD" -k 1 -t 0 _pleamar_byte 2>/dev/null
    if (( $+functions[_omp_precmd] )); then _omp_precmd; fi
    zle reset-prompt
}

# Read/write, not read-only: a read-only open of a FIFO blocks until a
# writer appears, which would freeze shell startup. Read/write never blocks.
exec {PLEAMAR_PROMPT_NUDGE_FD}<>"$_pleamar_nudge_fifo"
zle -F "$PLEAMAR_PROMPT_NUDGE_FD" _pleamar_nudge_handler
unset _pleamar_nudge_fifo
