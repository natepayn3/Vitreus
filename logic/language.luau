-- The language of the shell is the session's: the engine starts the scene in it by itself (LC_ALL, LC_MESSAGES, LANG, the first that
-- says something; a language with a folder in lang/ is itself, anything else is English), as the scene's own `locale`, which the
-- translations make exist — no fact of that name may be declared. There is nothing to choose in Settings and nothing the logic keeps.
-- The one override is outside the logic, so that the separate scenes hear it as well: a line in the data folder's `language` file,
-- which the launchers turn into the LC_MESSAGES each scene starts with (bin/vitreus-lang).
--
-- What is left for the logic is the texts it writes itself: they keep the language they were written in. Modules add their writer to
-- `lang_hooks` (table.insert(lang_hooks, fn)) and the writers are run when `locale` changes, which is how a translator looks at a
-- language without logging out:
--
--   pleamar --say vitreus "fact locale es"        (and "fact locale en" to come back)
--
-- The hooks table is a local of this module and the global is that same table, so the identity survives (CLAUDE.md: a handler must
-- not read a stale copy of a shared table).
return function()
    local hooks = lang_hooks or {}          -- made here if nothing made it yet (vitreus.luau leaves it empty for the modules)
    lang_hooks = hooks
    on("fact:locale", function()
        for _, fn in ipairs(hooks) do
            local ok, err = pcall(fn)
            if not ok then log("language · a hook could not rewrite its texts:", err) end
        end
    end)
end
