-- Minimal (Settings > Bar > position): its hidden corner tabs are called with the keyboard (or any key bind
-- that sends the event) and put back the same way; the pointer near a corner calls them too
-- (pages/bar_minimal_state.plm). The two events are `bar_min_l` (the left corner: workspaces) and `bar_min_r`
-- (the right corner: the bar's clock, title, tray, search, settings and controls), sent with
--   pleamar --say vitreus "emit bar_min_l"
-- or bound to a key as the shell's other events are.
return function()
    on("bar_min_l", function() fact.min_lcall = not fact.min_lcall end)
    on("bar_min_r", function() fact.min_rcall = not fact.min_rcall end)
end
