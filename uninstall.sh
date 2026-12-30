#!/bin/zsh
launchctl bootout gui/$UID/uk.noaharram.EdgeSwipe 2>/dev/null
rm -rf ~/Applications/EdgeSwipe.app ~/Library/LaunchAgents/uk.noaharram.EdgeSwipe.plist ~/Library/Logs/EdgeSwipe.log
defaults delete uk.noaharram.EdgeSwipe 2>/dev/null
tccutil reset Accessibility uk.noaharram.EdgeSwipe
