-- Returns the POSIX paths of the items selected in the front MacExplorer window, one per line,
-- or "" when nothing is selected or MacExplorer isn't running.
--
-- Use it in Keyboard Maestro ("Execute an AppleScript"), with osascript in a shell script,
-- or in Script Editor.
-- The first run asks for permission in System Settings > Privacy & Security > Automation.

if application id "de.macexplorer.MacExplorer" is not running then return ""

tell application id "de.macexplorer.MacExplorer"
	set theItems to selection as alias list
end tell

set thePaths to {}
repeat with anItem in theItems
	set end of thePaths to POSIX path of (contents of anItem)
end repeat

set AppleScript's text item delimiters to linefeed
set theText to thePaths as text
set AppleScript's text item delimiters to ""
return theText
