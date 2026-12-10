import QtQuick
import qs.Commons

// A vertical or horizontal fade into the card's background, for the edges
// where scrolled content would otherwise be cut off mid-line.
Rectangle {
  property bool horizontal: false
  property bool reversed: false
  readonly property color solid: Color.menu.background
  readonly property color clear: Qt.rgba(solid.r, solid.g, solid.b, 0)
  gradient: Gradient {
    orientation: horizontal ? Gradient.Horizontal : Gradient.Vertical
    GradientStop { position: 0; color: reversed ? clear : solid }
    GradientStop { position: 1; color: reversed ? solid : clear }
  }
}
