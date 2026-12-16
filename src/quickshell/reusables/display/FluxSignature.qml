import QtQuick
import QtQuick.Shapes
import "FluxSignatureData.js" as Data

// The FLUX mark as a single pen stroke. `progress` runs the pen from the start
// of the F (0) to the end of the stroke (1); `tail` erases from the start, so
// animating it after `progress` lets the ink flow away.
Item {
    id: root

    property string mark: "wordmark"        // "wordmark" or "symbol"
    property real progress: 1
    property real tail: 0
    property color color: "white"
    property real strokeScale: 1

    readonly property var _data: Data.marks[root.mark] || Data.marks.wordmark
    readonly property var _vb: root._data.viewBox
    readonly property real _total: {
        let sum = 0;
        for (let i = 0; i < root._data.paths.length; i++) sum += root._data.paths[i].length;
        return sum;
    }
    readonly property real _stroke: root._data.strokeWidth * root.strokeScale

    implicitWidth: root._vb[2]
    implicitHeight: root._vb[3]

    component Stroke: ShapePath {
        required property int index
        readonly property var entry: index < root._data.paths.length ? root._data.paths[index] : null
        readonly property real length: entry ? entry.length : 0
        // Arc-length window of this sub-path inside the whole stroke.
        readonly property real start: {
            let acc = 0;
            for (let i = 0; i < index && i < root._data.paths.length; i++) acc += root._data.paths[i].length;
            return acc;
        }
        readonly property real head: Math.max(0, Math.min(length, root.progress * root._total - start))
        readonly property real cut: Math.max(0, Math.min(length, root.tail * root._total - start))
        readonly property real visibleLength: head - cut

        strokeColor: visibleLength > 0.01 ? root.color : "transparent"
        strokeWidth: root._stroke
        fillColor: "transparent"
        capStyle: ShapePath.RoundCap
        joinStyle: ShapePath.RoundJoin
        // Dash lengths are in units of the stroke width.
        strokeStyle: (head < length - 0.01 || cut > 0.01) ? ShapePath.DashLine : ShapePath.SolidLine
        dashPattern: [Math.max(0.0001, visibleLength / root._stroke), (length + 100) / root._stroke]
        dashOffset: -cut / root._stroke

        PathSvg { path: entry ? entry.d : "" }
    }

    Item {
        width: root._vb[2]
        height: root._vb[3]
        anchors.centerIn: parent
        scale: Math.min(root.width / root._vb[2], root.height / root._vb[3])

        Shape {
            x: -root._vb[0]
            y: -root._vb[1]
            width: root._vb[0] + root._vb[2]
            height: root._vb[1] + root._vb[3]
            preferredRendererType: Shape.CurveRenderer

            Stroke { index: 0 }
            Stroke { index: 1 }
            Stroke { index: 2 }
        }
    }
}
