// Adapted from Omarchy shell/Ui/PanelSeparator.qml.
// MIT, Copyright (c) David Heinemeier Hansson.
// haseen compatibility: a thin wrapper over haseen's own PanelSeparator
// (qs.Haseen.Widgets, the same rule), so the two cannot drift (plan 224).
import QtQuick
import qs.Commons as Commons
import qs.Haseen.Widgets as HaseenWidgets

// 1px horizontal divider for panel sections. The alpha-on-foreground tint
// keeps the rule legible against the panel background without competing
// with text or borders. Omarchy's API: `foreground`, `strength` (0.12).
HaseenWidgets.PanelSeparator {
  id: root

  foreground: Commons.Color.foreground
}
