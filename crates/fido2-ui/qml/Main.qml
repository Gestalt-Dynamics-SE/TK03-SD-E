pragma ComponentBehavior: Bound
import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Gestalt.Fido2

ApplicationWindow {
    id: window
    width: 1120
    height: 760
    minimumWidth: 720
    minimumHeight: 520
    visible: true
    title: "Sorry-Dave-esc"
    color: "#030704"
    palette.window: "#090c09"
    palette.windowText: "#f0eddf"
    palette.text: "#f0eddf"
    palette.button: "#171a16"
    palette.buttonText: "#f0eddf"
    palette.highlight: "#74ff8a"
    palette.highlightedText: "#050805"
    font.family: "sans-serif"
    font.pixelSize: 14
    property bool aide: false
    property string confirmationPlan: ""
    property string confirmationDescription: ""
    readonly property bool large: width >= 1000
    readonly property color ivoire: "#f0eddf"
    readonly property color ambre: "#ffc247"
    Controleur { id: controleur }

    component ConsoleButton: Button {
        id: button
        implicitHeight: 46
        padding: 12
        contentItem: Text {
            text: button.text
            color: button.enabled ? (button.checked ? "#080a07" : window.ivoire) : "#8c8c80"
            font: button.font
            horizontalAlignment: Text.AlignHCenter
            verticalAlignment: Text.AlignVCenter
            wrapMode: Text.WordWrap
        }
        background: Rectangle {
            radius: 5
            border.width: button.activeFocus ? 2 : 1
            border.color: button.activeFocus ? "#74ff8a" : (button.enabled ? "#c5c5ae" : "#565b50")
            color: button.checked ? "#e9e6d5" : (button.down ? "#34402e" : (button.hovered ? "#252e22" : "#121611"))
        }
    }
    component ConsolePanel: Rectangle {
        color: "#070a07"
        radius: 6
        border.color: "#a3aa91"
        border.width: 1
    }
    component AideText: Label {
        color: window.ivoire
        wrapMode: Text.WordWrap
        text: "Une clé détectée ne prouve pas une authentification réussie.\n\nLes mêmes protections, avec ou sans guide.\n\nPrérequis et clés\nLe diagnostic ne modifie rien.\n\nConfiguration sudo\nUne session administrateur distincte est nécessaire. Enrôlez, testez la clé et le mot de passe, puis examinez le plan avant de confirmer.\n\nPreuves isolées\nUn test réussi n’atteste pas à lui seul une connexion complète ni toutes les piles PAM.\n\nRécupération\nLe moteur conserve ses propres contrôles et sauvegardes. Fermer la session ne signifie pas restaurer une configuration déjà appliquée."
    }
    Timer {
        interval: 100
        repeat: true
        running: controleur.occupe || controleur.auth_active
        onTriggered: {
            controleur.recevoir()
            if (controleur.auth_prompt.length > 0 && !inputDialog.visible)
                inputDialog.open()
            else if (controleur.auth_prompt.length === 0 && inputDialog.visible)
                inputDialog.close()
        }
    }
    Dialog {
        id: inputDialog
        anchors.centerIn: parent
        width: Math.min(window.width - 48, 520)
        modal: true
        closePolicy: Popup.NoAutoClose
        title: controleur.auth_secret ? "Saisie confidentielle" : "Réponse au moteur"
        standardButtons: Dialog.Ok | Dialog.Cancel
        contentHeight: secretContent.implicitHeight
        ColumnLayout {
            id: secretContent
            width: inputDialog.availableWidth
            Label { text: controleur.auth_prompt; textFormat: Text.PlainText; wrapMode: Text.WordWrap; Layout.fillWidth: true }
            TextField {
                id: secretInput
                Layout.fillWidth: true
                maximumLength: 1024
                color: window.ivoire
                selectionColor: "#74ff8a"
                selectedTextColor: "#050805"
                background: Rectangle { color: "#090d08"; border.color: "#c5c5ae"; radius: 3 }
                echoMode: controleur.auth_secret ? TextInput.Password : TextInput.Normal
                inputMethodHints: Qt.ImhSensitiveData | Qt.ImhNoPredictiveText | Qt.ImhNoAutoUppercase
            }
        }
        onOpened: secretInput.forceActiveFocus()
        onAccepted: {
            let response = secretInput.text
            secretInput.clear()
            controleur.auth_repondre(response)
            response = ""
        }
        onRejected: { secretInput.clear(); controleur.auth_annuler() }
        onClosed: secretInput.clear()
    }
    Dialog {
        id: applyDialog
        anchors.centerIn: parent
        width: Math.min(window.width - 48, 620)
        height: Math.min(window.height - 48, 450)
        modal: true
        title: "Confirmer l’application du plan sudo"
        standardButtons: Dialog.Ok | Dialog.Cancel
        ScrollView {
            id: planScroll
            anchors.fill: parent
            contentWidth: availableWidth
            TextArea {
                width: planScroll.availableWidth
                readOnly: true
                wrapMode: TextEdit.Wrap
                textFormat: TextEdit.PlainText
                color: window.ivoire
                background: Rectangle { color: "#090d08" }
                text: window.confirmationDescription + "\n\nEmpreinte du plan :\n" + window.confirmationPlan
            }
        }
        onAccepted: controleur.auth_appliquer(window.confirmationPlan)
        onClosed: { window.confirmationPlan = ""; window.confirmationDescription = "" }
    }
    Dialog {
        id: rollbackDialog
        anchors.centerIn: parent
        width: Math.min(window.width - 48, 520)
        modal: true
        title: "Confirmer le retour arrière"
        standardButtons: Dialog.Ok | Dialog.Cancel
        Label { width: parent.width; text: "Demander au moteur d’annuler la dernière transaction disponible : enrôlement de clé, service de test ou configuration sudo. Le moteur vérifiera les préconditions et signalera le résultat de la restauration. Plusieurs retours arrière peuvent être nécessaires après une interruption."; wrapMode: Text.WordWrap }
        onAccepted: controleur.auth_action(6, false)
    }
    // The smoke test invokes exactly the handlers used by the visible buttons.
    Timer {
        interval: 350
        running: controleur.smoke
        onTriggered: {
            controleur.auth_ouvrir()
            if (controleur.auth_active || controleur.auth_busy) {
                controleur.diagnostic_test("Échec du test graphique : une session privilégiée a été ouverte en démonstration.")
                Qt.exit(1)
                return
            }
            controleur.lancer(false)
            if (!controleur.demonstration || controleur.occupe || controleur.titre.indexOf("fictif") < 0
                    || controleur.resultat.indexOf("Outil de découverte") < 0 || controleur.erreur.length > 0) {
                controleur.diagnostic_test("Échec du test graphique : résultat prérequis incorrect.")
                Qt.exit(1)
                return
            }
            controleur.lancer(true)
            if (controleur.titre.indexOf("fictif") < 0 || controleur.resultat.indexOf("Clé de démonstration") < 0
                    || controleur.erreur.length > 0 || controleur.occupe) {
                controleur.diagnostic_test("Échec du test graphique : résultat clés incorrect.")
                Qt.exit(1)
                return
            }
            if (fond.status !== Image.Ready || signature.status !== Image.Ready) {
                controleur.diagnostic_test("Échec du test graphique : identité visuelle indisponible.")
                Qt.exit(1)
                return
            }
            // No session exists: exercise only the confidential-input widget.
            controleur.auth_secret = true
            controleur.auth_prompt = "Saisie fictive du test graphique"
            inputDialog.open()
            secretInput.text = "valeur-fictive"
            if (secretInput.echoMode !== TextInput.Password) {
                secretInput.clear()
                Qt.exit(1)
                return
            }
            inputDialog.reject()
            controleur.auth_prompt = ""
            if (secretInput.text.length !== 0 || controleur.auth_active) {
                controleur.diagnostic_test("Échec du test graphique : saisie non effacée ou session inattendue.")
                Qt.exit(1)
                return
            }
            controleur.diagnostic_test("Deux actions fictives, saisie annulée et ressources visuelles vérifiées ; surface " + window.contentItem.width + "x" + window.contentItem.height + ".")
            window.close()
        }
    }
    Image {
        id: fond
        anchors.fill: parent
        source: "qrc:/identite/SorryDave-Esc.jpeg"
        sourceClipRect: Qt.rect(50, 50, 1950, 1950)
        fillMode: Image.Stretch
        opacity: 0.7
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 19
        color: "#030704"
    }
    Rectangle {
        anchors.fill: parent
        anchors.margins: 11
        color: "transparent"
        border.color: "#53e96d"
        border.width: 2
    }
    ColumnLayout {
        anchors.fill: parent
        anchors.margins: 23
        spacing: 9
        RowLayout {
            Layout.fillWidth: true
            spacing: 9
            ConsolePanel {
                Layout.fillWidth: true
                Layout.preferredHeight: window.large ? 112 : 98
                RowLayout {
                    anchors.fill: parent
                    anchors.margins: 18
                    spacing: 12
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 7
                        Label {
                            text: "Sorry-Dave-esc"
                            color: window.ivoire
                            font.pixelSize: window.large ? 35 : 27
                            font.letterSpacing: window.large ? 4 : 2
                            font.weight: Font.DemiBold
                            Layout.fillWidth: true
                        }
                        Label {
                            text: "GESTALT DYNAMICS-SE"
                            color: "#c1c6b4"
                            font.pixelSize: window.large ? 14 : 11
                            font.letterSpacing: 3
                        }
                    }
                    Rectangle {
                        implicitWidth: badge.implicitWidth + 20
                        implicitHeight: 34
                        radius: 5
                        color: "#050805"
                        border.color: window.ambre
                        Label {
                            id: badge
                            anchors.centerIn: parent
                            text: controleur.demonstration ? "DÉMONSTRATION" : (controleur.auth_active ? "SESSION ADMIN" : "LECTURE LOCALE")
                            color: window.ambre
                            font.pixelSize: window.large ? 13 : 11
                            font.letterSpacing: 1
                        }
                    }
                }
            }
            ConsolePanel {
                Layout.preferredWidth: window.large ? 164 : 100
                Layout.preferredHeight: window.large ? 112 : 98
                // Geometric HAL lens: decoration only, never an authentication indicator.
                Rectangle {
                    anchors.centerIn: parent
                    width: window.large ? 94 : 82
                    height: width
                    radius: width / 2
                    color: "#282b26"
                    border.color: "#a0a292"
                    border.width: 2
                    Rectangle {
                        anchors.fill: parent
                        anchors.margins: 7
                        radius: width / 2
                        color: "#090302"
                        border.color: "#611915"
                        border.width: 2
                        Rectangle {
                            anchors.centerIn: parent
                            width: parent.width * 0.68
                            height: width
                            radius: width / 2
                            color: "#450705"
                            border.color: "#8a1008"
                            Rectangle {
                                anchors.centerIn: parent
                                width: parent.width * 0.57
                                height: width
                                radius: width / 2
                                color: "#d71908"
                                Rectangle {
                                    anchors.centerIn: parent
                                    width: parent.width * 0.39
                                    height: width
                                    radius: width / 2
                                    color: "#ffdb62"
                                }
                            }
                        }
                        Rectangle {
                            x: parent.width * 0.3
                            y: parent.height * 0.13
                            width: parent.width * 0.37
                            height: 4
                            radius: 2
                            color: "#e2bfb2"
                            opacity: 0.78
                        }
                    }
                }
            }
        }
        RowLayout {
            Layout.fillWidth: true
            Layout.fillHeight: true
            spacing: 9
            ConsolePanel {
                visible: window.large
                Layout.preferredWidth: 150
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 11
                    spacing: 13
                    Label { text: "ACTIONS"; color: "#9ea88f"; font.pixelSize: 11; font.letterSpacing: 2 }
                    ConsoleButton {
                        text: "VÉRIFIER LES\nPRÉREQUIS"
                        implicitHeight: 62
                        Layout.fillWidth: true
                        enabled: !controleur.occupe && !controleur.auth_active
                        onClicked: controleur.lancer(false)
                    }
                    ConsoleButton {
                        text: "VOIR LES\nCLÉS"
                        implicitHeight: 62
                        Layout.fillWidth: true
                        enabled: !controleur.occupe && !controleur.auth_active
                        onClicked: controleur.lancer(true)
                    }
                    ConsoleButton {
                        text: "COMPRENDRE"
                        Layout.fillWidth: true
                        checkable: true
                        checked: window.aide
                        onClicked: window.aide = !window.aide
                    }
                    Item { Layout.fillHeight: true }
                    Label { text: "FIDO2 / U2F\nMODULE AUTONOME"; color: "#a0a992"; font.pixelSize: 10; lineHeight: 1.5 }
                }
            }
            ConsolePanel {
                Layout.fillWidth: true
                Layout.fillHeight: true
                clip: true
                Image {
                    id: signature
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    width: Math.min(parent.width * 0.78, 510)
                    height: width
                    source: "qrc:/identite/SorryDave-Esc.jpeg"
                    // Show the original ouroboros; the source JPEG is unchanged.
                    sourceClipRect: Qt.rect(570, 590, 940, 970)
                    fillMode: Image.PreserveAspectFit
                    opacity: window.large ? 0.32 : 0.2
                }
                ScrollView {
                    id: mainScroll
                    anchors.fill: parent
                    anchors.margins: window.large ? 21 : 16
                    contentWidth: availableWidth
                    clip: true
                    ColumnLayout {
                        width: mainScroll.availableWidth
                        spacing: 14
                        Label {
                            text: "VOS CLÉS. VOTRE ACCÈS."
                            color: window.ivoire
                            font.pixelSize: window.large ? 25 : 21
                            font.letterSpacing: 1.6
                            font.weight: Font.DemiBold
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                        Label { text: "EXAMINER AVANT DE CONFIGURER."; color: "#c0c7b5"; font.pixelSize: 11; font.letterSpacing: 1.1; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        CheckBox {
                            id: modeCheck
                            visible: controleur.smoke
                            text: "Démonstration — données fictives"
                            checked: controleur.demonstration
                            enabled: !controleur.occupe && !controleur.auth_active && !controleur.smoke
                            onClicked: controleur.changer_mode(checked)
                            indicator: Rectangle {
                                implicitWidth: 22
                                implicitHeight: 22
                                x: modeCheck.leftPadding
                                y: (modeCheck.height - height) / 2
                                radius: 3
                                color: "#090d08"
                                border.width: modeCheck.activeFocus ? 2 : 1
                                border.color: modeCheck.activeFocus ? "#74ff8a" : "#c5c5ae"
                                Text {
                                    anchors.centerIn: parent
                                    text: modeCheck.checked ? "✓" : ""
                                    color: "#74ff8a"
                                    font.pixelSize: 18
                                    font.bold: true
                                }
                            }
                        }
                        GridLayout {
                            columns: mainScroll.availableWidth >= 440 ? 2 : 1
                            columnSpacing: 12
                            rowSpacing: 10
                            Layout.fillWidth: true
                            ConsoleButton { text: "VÉRIFIER LES PRÉREQUIS"; Layout.fillWidth: true; enabled: !controleur.occupe && !controleur.auth_active; onClicked: controleur.lancer(false) }
                            ConsoleButton { text: "VOIR LES CLÉS"; Layout.fillWidth: true; enabled: !controleur.occupe && !controleur.auth_active; onClicked: controleur.lancer(true) }
                        }
                        Label {
                            text: controleur.demonstration ? "Données fictives — aucun accès au système." : (controleur.auth_active ? "Session administrateur : opérations explicites sur le service sudo." : "Lecture locale : rien ne démarre avant votre clic.")
                            color: "#d4dac8"
                            wrapMode: Text.WordWrap
                            Layout.fillWidth: true
                        }
                        Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#9ca58d" }
                        Label { text: "CONFIGURER L’ACCÈS SUDO"; color: window.ivoire; font.letterSpacing: 1; font.bold: true; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        Label { text: "Actions réelles hors démonstration. Le moteur contrôle l’autorisation et la récupération."; color: "#d4dac8"; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        ConsoleButton {
                            text: controleur.auth_active ? "FERMER LA SESSION ADMINISTRATEUR" : "OUVRIR UNE SESSION ADMINISTRATEUR"
                            Layout.fillWidth: true
                            enabled: !controleur.demonstration && !controleur.smoke && (controleur.auth_active || !controleur.occupe)
                            onClicked: controleur.auth_active ? controleur.auth_fermer() : controleur.auth_ouvrir()
                        }
                        ComboBox {
                            id: authProfile
                            Layout.fillWidth: true
                            enabled: controleur.auth_active && !controleur.auth_busy
                            model: ["Profil : présence / appui", "Profil : PIN"]
                        }
                        GridLayout {
                            columns: mainScroll.availableWidth >= 440 ? 2 : 1
                            Layout.fillWidth: true
                            columnSpacing: 10
                            rowSpacing: 10
                            enabled: controleur.auth_active && !controleur.auth_busy
                            ConsoleButton { text: "ENRÔLER UNE CLÉ"; Layout.fillWidth: true; onClicked: controleur.auth_action(1, authProfile.currentIndex === 1) }
                            ConsoleButton { text: "TESTER LA CLÉ"; Layout.fillWidth: true; onClicked: controleur.auth_action(2, authProfile.currentIndex === 1) }
                            ConsoleButton { text: "TESTER LE MOT DE PASSE"; Layout.fillWidth: true; onClicked: controleur.auth_action(3, false) }
                            ConsoleButton { text: "PRÉVISUALISER LE PLAN SUDO"; Layout.fillWidth: true; onClicked: controleur.auth_action(4, authProfile.currentIndex === 1) }
                            ConsoleButton {
                                text: "APPLIQUER LE PLAN…"
                                Layout.fillWidth: true
                                enabled: controleur.auth_plan.length > 0
                                onClicked: {
                                    window.confirmationPlan = controleur.auth_plan
                                    window.confirmationDescription = controleur.auth_plan_text
                                    applyDialog.open()
                                }
                            }
                            ConsoleButton { text: "RESTAURER…"; Layout.fillWidth: true; onClicked: rollbackDialog.open() }
                            ConsoleButton { text: "ACTUALISER L’ÉTAT"; Layout.fillWidth: true; onClicked: controleur.auth_action(7, false) }
                        }
                        ConsoleButton { text: "ANNULER L’OPÉRATION"; visible: controleur.auth_active && controleur.auth_busy; Layout.fillWidth: true; onClicked: controleur.auth_annuler() }
                        Label { text: controleur.auth_text; textFormat: Text.PlainText; color: window.ivoire; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        Label { text: controleur.auth_state; textFormat: Text.PlainText; color: window.ambre; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        TextArea { visible: controleur.auth_plan.length > 0; text: controleur.auth_plan_text; textFormat: TextEdit.PlainText; readOnly: true; wrapMode: TextEdit.Wrap; Layout.fillWidth: true; color: window.ivoire; background: Rectangle { color: "#ed080b07" } }
                        RowLayout {
                            visible: controleur.occupe
                            BusyIndicator { running: controleur.occupe; implicitWidth: 30; implicitHeight: 30 }
                            Label { text: controleur.auth_busy ? "Opération du moteur en cours…" : "Lecture en cours…"; color: window.ivoire }
                        }
                        Label { text: controleur.erreur; visible: text.length > 0; color: "#ff8f80"; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        Label { text: controleur.titre; color: window.ivoire; font.pixelSize: 17; font.bold: true; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        Label { text: controleur.resultat; color: window.ivoire; textFormat: Text.PlainText; wrapMode: Text.WordWrap; Layout.fillWidth: true }
                        RowLayout {
                            Layout.fillWidth: true
                            ConsoleButton { id: detailsButton; text: "DÉTAILS TECHNIQUES"; checkable: true; visible: controleur.details.length > 0; Layout.fillWidth: true }
                            ConsoleButton { text: "COMPRENDRE"; visible: !window.large; checkable: true; checked: window.aide; onClicked: window.aide = !window.aide; Layout.fillWidth: true }
                        }
                        TextArea {
                            visible: detailsButton.checked && controleur.details.length > 0
                            text: controleur.details
                            textFormat: TextEdit.PlainText
                            readOnly: true
                            wrapMode: TextEdit.Wrap
                            Layout.fillWidth: true
                            color: window.ivoire
                            font.family: "monospace"
                            background: Rectangle { color: "#ef080b07"; border.color: "#59644c"; radius: 4 }
                        }
                        AideText { visible: window.aide && !window.large; Layout.fillWidth: true }
                    }
                }
            }
            ConsolePanel {
                visible: window.large && window.aide
                Layout.preferredWidth: 200
                Layout.fillHeight: true
                ColumnLayout {
                    anchors.fill: parent
                    anchors.margins: 16
                    Label { text: "COMPRENDRE"; color: window.ivoire; font.letterSpacing: 2; font.pixelSize: 15 }
                    Rectangle { Layout.fillWidth: true; implicitHeight: 1; color: "#a3aa91" }
                    ScrollView {
                        id: helpScroll
                        Layout.fillWidth: true
                        Layout.fillHeight: true
                        contentWidth: availableWidth
                        clip: true
                        AideText { width: helpScroll.availableWidth }
                    }
                }
            }
        }
        ConsolePanel {
            Layout.fillWidth: true
            implicitHeight: footerText.implicitHeight + 18
            Label {
                id: footerText
                anchors.fill: parent
                anchors.margins: 9
                text: "MODULE FIDO2 AUTONOME  ·  PREUVES PAR SERVICE, AUTORISATIONS DANS LE MOTEUR ADA"
                color: "#c5cbb9"
                font.pixelSize: 10
                font.letterSpacing: 1
                wrapMode: Text.WordWrap
            }
        }
    }
}
