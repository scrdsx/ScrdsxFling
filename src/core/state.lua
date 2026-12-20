-- Small shared runtime state (not saved). Written by main / features, read anywhere.
return {
	menuOpen = false, -- the menu is showing (click tools stay quiet so clicks in the menu never grab or teleport)
	notify = function() end, -- replaced by main with the window's notify
}
