-- Returns the POSIX path of the folder shown in the front MacExplorer window
-- (the Desktop folder when no MacExplorer window is open), or "" when MacExplorer isn't running.
--
-- Use it in Keyboard Maestro ("Execute an AppleScript", save results to a variable),
-- with osascript in a shell script, or in Script Editor.
-- The first run asks for permission in System Settings > Privacy & Security > Automation.

if application id "de.macexplorer.MacExplorer" is not running then return ""

tell application id "de.macexplorer.MacExplorer"
	set theFolder to insertion location as alias
end tell
return POSIX path of theFolder
