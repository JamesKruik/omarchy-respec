import QtQuick
import qs.Commons as Commons

// Loaded once when the shell starts, whatever is on the bar. The script makes
// sure that restarting the shell does not ask again.
QtObject {
  // execArgv keeps the shell's own memory settings out of the apps opened.
  Component.onCompleted: Commons.Util.execArgv(
    [decodeURIComponent(String(Qt.resolvedUrl("bin/respec")).replace(/^file:\/\//, "")), "offer-restore"])
}
