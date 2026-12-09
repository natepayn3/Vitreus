-- The language choice: `fact.language` (system | english | spanish, in vitreus.plm) is turned into the scene's `locale` (`en`, `es`),
-- which the translations table in lang/es/ui.plm makes exist by itself — no fact of that name may be declared here. The choice is kept
-- in language.json in the shell's data folder and read back at start. Modules add to `lang_hooks` (table.insert(lang_hooks, fn)) to
-- rewrite the texts the logic writes itself when the language changes (spec S11); the hooks table is a local of this module and the
-- global is that same table, so the identity survives (CLAUDE.md: a handler must not read a stale copy of a shared table).
return function()
    local LOCALES = { english = "en", spanish = "es" }
    -- «System» is what the session says: LC_ALL, LC_MESSAGES, LANG, the first that says something and is not C/POSIX; es → es, anything else → en.
    local function system_locale()
        for _, v in ipairs({ "LC_ALL", "LC_MESSAGES", "LANG" }) do
            local ok, value = pcall(sys.ask, "env", v)
            if ok and type(value) == "string" and value ~= "" and value ~= "C" and value ~= "POSIX" then
                return value:sub(1, 2):lower() == "es" and "es" or "en"
            end
        end
        log("language · the session's language could not be asked: LC_ALL, LC_MESSAGES and LANG are empty or refused (the scene asks for the `env` service). English, which is how the scene is written")
        return "en"
    end
    local function speak()
        fact.locale = LOCALES[fact.language] or system_locale()
    end
    local hooks = lang_hooks or {}          -- made here if nothing made it yet (vitreus.luau leaves it empty for the modules)
    lang_hooks = hooks
    local function run_hooks()
        for _, fn in ipairs(hooks) do
            local ok, err = pcall(fn)
            if not ok then log("language · a hook could not rewrite its texts:", err) end
        end
    end
    local ok, saved = pcall(sys.ask, "files.read", "language.json", "json")
    if ok and type(saved) == "table" then
        local lang = saved.language
        if lang == "system" or lang == "english" or lang == "spanish" then fact.language = lang end
    end
    speak()
    run_hooks()
    on("fact:language", function()
        speak()
        run_hooks()
        pcall(sys.call, "files.write", "language.json", { language = fact.language })
    end)
end
