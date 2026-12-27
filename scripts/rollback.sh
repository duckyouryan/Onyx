#!/bin/sh
if [ "$1" != now ]; then
	sleep "${1:-100}"
fi
killall onyxd onyx-hci BlueTool BTServer BTLEServer BTAvrcp BTMap BTPbap 2>/dev/null
sleep 1
launchctl load /System/Library/LaunchDaemons/com.apple.BlueTool.plist
launchctl load /System/Library/LaunchDaemons/com.apple.BTServer.le.plist
launchctl load /System/Library/LaunchDaemons/com.apple.BTServer.avrcp.plist
launchctl load /System/Library/LaunchDaemons/com.apple.BTServer.map.plist
launchctl load /System/Library/LaunchDaemons/com.apple.BTServer.pbap.plist
launchctl load /System/Library/LaunchDaemons/com.apple.BTServer.plist
launchctl unload /var/root/com.fuckyouryan.onyx.rollback.plist 2>/dev/null
echo "restored $(date) arg=${1:-timer}" >> /var/root/onyx-rollback.log
