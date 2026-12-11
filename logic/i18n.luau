-- The words the logic writes itself, in the language the scene is in. `tr` is the engine's: it hands back the
-- row of the scene's own `translations` for the language `locale` says, as written. A sentence that is built by
-- joining pieces must be one row with its slots, and then filled here:
--
--   local trf = require("logic/i18n")()
--   text.msg = trf("Could not delete {name}", { name = a.name })
--
-- (a row whose slots do not come back is a compile error in the catalogue; the engine checks that)
return function()
    return function(key, slots)
        local s = tr(key)
        if type(s) ~= "string" then return key end
        if not slots then return s end
        -- one pass over the row: what a slot is filled with is never read again, so a value that has `{word}` in it (a search typed
        -- in the finder, a file's name) stays as it was typed. A slot with no value given is left as written.
        return (s:gsub("{([%w_]+)}", function(k)
            local v = slots[k]
            if v == nil then return nil end
            return tostring(v)
        end))
    end
end
