// Adapted from Omarchy shell/Ui/PanelSectionHeader.qml.
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen compatibility: a thin wrapper over haseen's own PanelSectionHeader
// (qs.Haseen.Widgets), which draws the same caption, so the two cannot
// drift (plan 224). Omarchy's `fontFamily` and `fontSize` stay settable.
import QtQuick
import qs.Commons
import qs.Commons as Commons
import qs.Haseen.Widgets as HaseenWidgets

// Small-caps-style label that introduces a panel section ("DNS provider",
// "Wi-Fi networks", "Output device", "Paired devices"). Sits between a
// PanelSeparator and the content rows. Plain text, so a title carrying a
// device or network name never turns into rich text; room above the
// glyphs (0.15 of the size) so a clipping list never beheads it.
HaseenWidgets.PanelSectionHeader {
  id: root

  property string fontFamily: Style.font.family
  property real fontSize: Style.font.caption

  foreground: Commons.Color.foreground
  font.family: fontFamily
  font.pixelSize: fontSize
}
