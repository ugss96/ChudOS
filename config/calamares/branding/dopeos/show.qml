import QtQuick 2.0;
import calamares.slideshow 1.0;

Presentation
{
    id: presentation

    Timer {
        interval: 20000
        running: true
        repeat: true
        onTriggered: presentation.goToNextSlide()
    }

    Slide {
        Image {
            anchors.centerIn: parent
            width: 320
            height: 320
            fillMode: Image.PreserveAspectFit
            source: "logo.png"
        }
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: 40
            text: "Welcome to DopeOS"
            color: "white"
            font.pixelSize: 28
        }
    }

    Slide {
        Text {
            anchors.centerIn: parent
            text: "Fast. Clean. Yours."
            color: "white"
            font.pixelSize: 28
        }
    }
}
