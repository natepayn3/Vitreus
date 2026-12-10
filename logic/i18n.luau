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
        for k, v in pairs(slots or {}) do
            local value = (tostring(v):gsub("%%", "%%%%"))
            s = s:gsub("{" .. k .. "}", value)
        end
        return s
    end
end
