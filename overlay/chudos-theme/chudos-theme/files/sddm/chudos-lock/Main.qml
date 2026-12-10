//
// ChudOS Lock — SDDM greeter matching the ChudOS frosted rice.
//
import QtQuick 2.0
import SddmComponents 2.0

Rectangle {
    id: root
    color: "#0b0f12"

    // Wallpaper with a dark frost veil.
    Image {
        anchors.fill: parent
        source: "/usr/share/chudos/wallpaper/chudos-wallpaper.png"
        fillMode: Image.PreserveAspectCrop
        smooth: true
        asynchronous: true
    }
    Rectangle {
        anchors.fill: parent
        color: "#0b0f12"
        opacity: 0.52
    }
    Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0.0; color: "#22000000" }
            GradientStop { position: 0.45; color: "#00000000" }
            GradientStop { position: 1.0; color: "#55000000" }
        }
    }

    // Session selector — top left.
    ComboBox {
        id: sessionBox
        anchors.top: parent.top
        anchors.left: parent.left
        anchors.margins: 22
        width: 180
        height: 36

        model: sessionModel
        index: sessionModel.lastIndex >= 0 ? sessionModel.lastIndex : 0

        color: "#6612191f"
        borderColor: "#40ffffff"
        focusColor: "#eef3f6"
        hoverColor: "#aebbc4"
        menuColor: "#d812191f"
        textColor: "#eef3f6"
        font.family: "Inter"
        font.pixelSize: 12
        arrowIcon: Qt.resolvedUrl("arrow.svg")
        arrowColor: "#eef3f6"
    }

    // Clock — upper centre.
    Text {
        id: clock
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: parent.height * 0.28
        text: Qt.formatDateTime(new Date(), "hh:mm")
        color: "#f2f6f8"
        opacity: 0.96
        font.family: "Inter"
        font.bold: true
        font.pixelSize: Math.min(112, parent.width * 0.078)
    }

    Text {
        id: dateLabel
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: clock.bottom
        anchors.topMargin: 8
        text: Qt.formatDateTime(new Date(), "dddd, dd MMMM")
        color: "#b8c5cd"
        opacity: 0.92
        font.family: "Inter"
        font.pixelSize: 17
    }

    Timer {
        interval: 1000
        running: true
        repeat: true
        onTriggered: {
            var now = new Date()
            clock.text = Qt.formatDateTime(now, "hh:mm")
            dateLabel.text = Qt.formatDateTime(now, "dddd, dd MMMM")
        }
    }

    // Center frosted card.
    Rectangle {
        id: card
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.top: parent.top
        anchors.topMargin: parent.height * 0.49
        width: 420
        height: 270
        radius: 24
        color: "#6612171d"
        border.color: "#33ffffff"
        border.width: 1

        Rectangle {
            anchors.fill: parent
            anchors.margins: 1
            radius: 23
            color: "transparent"
            border.color: "#14ffffff"
            border.width: 1
        }

        Image {
            id: logo
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: parent.top
            anchors.topMargin: 28
            source: "/usr/share/chudos/rice/chudos-login.png"
            width: 96
            height: 96
            fillMode: Image.PreserveAspectFit
            smooth: true
            asynchronous: true
        }

        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: logo.bottom
            anchors.topMargin: 10
            text: userModel.lastUser ? userModel.lastUser : "user"
            color: "#eef3f6"
            opacity: 0.96
            font.family: "Inter"
            font.bold: true
            font.pixelSize: 16
        }

        Rectangle {
            id: pwBox
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: logo.bottom
            anchors.topMargin: 44
            width: 320
            height: 52
            color: "#73101418"
            border.color: password.activeFocus ? "#70ffffff" : "#2effffff"
            border.width: 1
            radius: 16

            Text {
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                verticalAlignment: Text.AlignVCenter
                text: "enter password…"
                color: "#9aa7af"
                font.family: "JetBrains Mono Nerd Font"
                font.pixelSize: 13
                visible: password.text.length === 0
            }

            TextInput {
                id: password
                anchors.fill: parent
                anchors.leftMargin: 16
                anchors.rightMargin: 16
                verticalAlignment: TextInput.AlignVCenter
                echoMode: TextInput.Password
                font.family: "JetBrains Mono Nerd Font"
                font.pixelSize: 13
                color: "#eef3f6"
                onAccepted: attemptLogin()
            }
        }

        Text {
            id: failText
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.top: pwBox.bottom
            anchors.topMargin: 10
            text: ""
            color: "#f87171"
            font.family: "Inter"
            font.pixelSize: 12
            visible: false
        }
    }

    Text {
        anchors.horizontalCenter: parent.horizontalCenter
        anchors.bottom: parent.bottom
        anchors.bottomMargin: 40
        text: "ChudOS"
        color: "#c7d2d9"
        opacity: 0.78
        font.family: "Inter"
        font.pixelSize: 12
    }

    function attemptLogin() {
        var user = userModel.lastUser
        if (!user && sddm.users.length > 0)
            user = sddm.users[0]
        sddm.login(user, password.text, sessionBox.index)
    }

    Keys.onPressed: {
        if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
            attemptLogin()
            event.accepted = true
        } else if (event.key === Qt.Key_Escape) {
            password.text = ""
            event.accepted = true
        }
    }

    Connections {
        target: sddm
        onLoginFailed: {
            failText.text = "wrong password"
            failText.visible = true
            password.text = ""
            password.focus = true
        }
    }

    Component.onCompleted: password.forceActiveFocus()
}
