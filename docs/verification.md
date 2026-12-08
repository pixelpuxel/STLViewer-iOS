# Prüfstand 25. November 2026

## Erweiterung 30. November 2026: OBJ-ZIP, Bildtexturen und Dateiempfang

Version 1.0.1, Build 5. Signiertes Release-Archiv und IPA sind erstellt und geprüft. Upload am 30. November 2026 um 21:56:10 Uhr bestätigt; live um 21:58:39 Uhr VALID / IN_BETA_TESTING, usesNonExemptEncryption=false, vorgesehener interner Testerzugang bestätigt. Maschinenlesbar: build/testflight-build-5.json. Die bestehende App-Store-Einreichung wird durch diesen TestFlight-Upload nicht ersetzt.

### Änderungen

- Neuer OBJReader mit getrennten Vertex-/UV-Indizes, negativen Indizes, Polygontriangulierung, MTL-Kd, d/Tr-Transparenz, map_Kd-Bildtexturen, relativen Unterordnern, Leerzeichen/Anführungszeichen und UV-Scale/Offset/Clamp. Die Wavefront-V-Koordinate wird an der UIKit-Bildgrenze einmal umgekehrt. Eigene Vierfarbenreferenz von oben sichtbar mit Rot/Grün oben, Blau/Gelb unten geprüft.
- Texturen über das vorhandene ImageIO dekodiert, maximal 4096 Pixel Kantenlänge pro Bild, insgesamt 32 Millionen dekodierte Texturpixel pro OBJ. Fehlende/defekte/zu große Bilder erhalten einen Hinweis und eine Materialfarbe. Reine OBJ/MTL-ZIPs benötigen kein Bild, wenn die MTL nur Materialfarben enthält. Keine neuen Abhängigkeiten.
- ZIP-Inhalte bleiben in einem virtuellen Archivnamensraum; keine Extraktion auf Archivpfade. Vollständiges Original-ZIP wird lokal gespeichert und bei erneutem Öffnen einschließlich aller Bilder gelesen. Bei mehreren OBJ-Dateien wird die erste angezeigt und benannt.
- Neuer SharedFileReceiver erhält suggestedName und verarbeitet lokale Datei-URLs, Datei-Repräsentationen sowie Daten-only-Exporte. Modelltypen und generische Dateidaten werden vor Vorschaubildern und URL-Repräsentationen bevorzugt. Typische opake STL-/ZIP-/OBJ-Exporte werden anhand der Dateisignatur erkannt. Haupt-App speichert ein erkanntes Archiv mit ZIP-Endung, auch wenn der vorübergehende Exportname auf .tmp endet.
- Apples Standard-UTIs public.standard-tesselated-geometry-format und public.geometry-definition-format zusätzlich als Dokumenttypen registriert. Dadurch ist „Öffnen mit“ nicht auf die eigenen Import-UTIs angewiesen.
- Öffentliche Datenschutzangaben bleiben zutreffend: keine Modell-Uploads, keine Telemetrie, keine automatische Übertragung von Chat-/Download-Links. Solche Links sind keine lokale Modelldatei; eine Meldung fordert die heruntergeladene Datei an.

### Verifikation

- 15 native Import-/Übergaberegressionen bestanden: build/zip-native-release.log; beim Release-Archiv nochmals bestanden.
- 21 XCTest-Tests bestanden: build/zip-render-verified.log und die Einzeltests in build/zip-ipad-verified.log. Einschließlich ZIP mit verschachtelter MTL/Bildreferenz und UV-Optionen, Wiederöffnen nach Entfernen der temporären Quelle, fehlender Textur, unsicheren Pfaden, Daten-only-Sender, Datei-URL-Sender, opaker STL, vorangestellter Bildvorschau sowie dauerhaftem Öffnen eines ZIP mit .tmp-Quelldateinamen.
- Reales vorhandenes Downloads-OBJ/MTL-ZIP separat gelesen: 7.354 Dreiecke, acht Teile, Kd 0.980392 und Transparenz 0.4, kein Bild im Archiv und keine Importwarnung. Protokoll build/zip-real-fixtures.log. Dieses private Modell wurde nicht in die App oder öffentliche Supportseite aufgenommen.
- iPhone, echter Dateien→Teilen→STL-Viewer-Weg: STL automatisch geöffnet, angezeigt, gespeichert und nach App-Neustart wieder geöffnet. Einzeltest testSTLShareFromFiles in build/ZIP-UI-iPhone-Final.xcresult bestanden (174,472 s). Der anfänglich zu strenge Bildfarbtest im selben Lauf schlug unter starker PBR-Reflexion fehl. Texturmaterialien verwenden anschließend matte Lambert-Beleuchtung; der Grafiktest prüft die tatsächliche Farbdominanz.
- Abschließender vollständiger Textur-ZIP-Teilen-Weg auf iPhone bestanden: build/ZIP-Share-iPhone-Verified.xcresult, build/zip-share-iphone-verified.log. Auf iPad ebenfalls bestanden: build/ZIP-Share-iPad-Verified.xcresult, build/zip-share-ipad-verified.log (177,192 s). Beide prüfen echte Systemdialoge, automatischen App-Wechsel, gerenderte Bildfarben und erneutes Öffnen nach vollständigem Beenden der App.
- Separat iPad Dateien→Öffnen mit→STL Viewer bestanden: testSTLOpenWithFromFiles in build/zip-ipad-verified.log (287,766 s). Dieser Lauf wurde nach bestandenem Öffnen-mit-Test für die spätere Textur-Darstellungsanpassung beendet; kein pauschal bestandener Gesamtlauf daraus abgeleitet.
- Letzte UV-/Ausrichtungsprüfung auf dem iPhone mit aktueller Produktionsimplementierung bestanden: build/ZIP-UV-Verified.xcresult. Sichtprüfung: build/zip-uv-proof/2104BC18-A129-41B0-9DF0-913161FA9FB7.png. Zusätzlich echte Teilen-/Vorher-/Nach-Neustart-Aufnahmen unter build/zip-share-iphone-proof und build/zip-share-ipad-proof. Aktuelle Aufnahme dem Nutzer vor Upload gezeigt.
- Release-Paket build/export-5/STLViewer.ipa geprüft: Version 1.0.1, Build 5, Distribution, get-task-allow=false, iPhone+iPad, Icon ohne Alpha, Share Extension und exakt dieselbe freigegebene App-Gruppe in App/Erweiterung. Reguläre Signierung und Upload ausschließlich über JWT.

Apple lehnte den ersten Upload 1.0 (4) mit 90062/90186 ab: Version 1.0 wurde inzwischen genehmigt und ihr Pre-Release-Train ist geschlossen. Deshalb Marketing-Version 1.0.1 und neue Buildnummer 5 gesetzt und erneut archiviert. Fastlane verwendet für Status, Upload-Abschluss und Store-Vorbereitung jetzt die Projekt-Marketing-Version statt einer fest codierten 1.0; der Projektgenerator erhält diese Version. Der Paketprüfer kontrolliert explizit die erwartete Marketing-Version und dieselben Versionswerte in Haupt-App/Erweiterung. Es wurde kein fehlgeschlagener Upload als verfügbar gemeldet.

Prüfgrenzen: Der konkrete ChatGPT-Senderdialog und die damals gemeldete Fehlermeldung lagen nicht vor. Gleichartige NSItemProvider-Repräsentationen sind gezielt getestet; die realen iOS-Systemwege wurden auf Simulatoren geprüft. Physische Geräte bleiben für den Nutzertest über TestFlight offen. 3MF-Bildtexturen, kombinierte 3MF-Materialgruppen und ZIPs mit mehreren auswählbaren OBJ-Modellen sind weiterhin eingeschränkt.

## Erfolgreicher STL-Systemtest am 27. November 2026

Der zuvor offene echte Dateien-/Teilen-Test ist jetzt auf **iPhone und iPad bestanden**. Getestet wurde die unveränderte App-Implementierung mit korrekt signierten Simulator-Paketen. Keine neue App-Version hochgeladen und die App-Store-Einreichung nicht geändert.

### Vollständiger realer UI-Ablauf

1. Eine gültige Datei `Senden-an-Test.stl` (119 Byte, ein Dreieck, 20 × 20 mm) nur als Quelle in Documents abgelegt; zunächst kein Bibliothekseintrag.
2. Apples Dateien-App öffnen, „Auf meinem iPhone/iPad → STL Viewer“ aufrufen, die Datei lange drücken und **Teilen** wählen.
3. Im tatsächlichen Systemdialog von `com.apple.SharingUIService` erscheint die echte **STL Viewer**-Erweiterung mit App-Icon. Kein simuliertes Share-Sheet und kein direkt aufgerufener Importlink im Test.
4. App-Symbol antippen. Die Haupt-App muss ohne weiteren Startknopf in den Vordergrund wechseln. Modellname, Dreieck-/Teilzahl und tatsächliches Rendering im 3D-Viewport werden geprüft. Die Renderprüfung wartet auf cyanfarbene Modellpixel, da SceneKits erste Metal-Ausgabe nach dem Accessibility-Baum eintreffen kann.
5. Haupt-App vollständig beenden, neu starten und das Modell über „Deine Modelle“ erneut öffnen. Geometrie und sichtbares Rendering erneut bestätigt.
6. Zusätzlich die tatsächlich angelegte Datei unter Documents/Modelle/<Batch-ID>/ mit der Quelle bytegenau verglichen. Genau eine neue Kopie pro Teilen-Vorgang: iPhone zwei Kopien nach zwei bewussten Testvorgängen, iPad eine Kopie nach einem Vorgang.

### Nachweise

- iPhone 17 Pro Max, iOS 26.5: `build/Share-E2E-iPhone-Rendered.xcresult`, `build/share-e2e-iphone-rendered.log`; erfolgreicher erster vollständiger Vorgang zusätzlich in `build/Share-E2E-Full.xcresult` (157,975 Sekunden).
- iPad, iOS 26.5: `build/Share-E2E-iPad-Final.xcresult`, `build/share-e2e-ipad-final.log` (172,031 Sekunden).
- Je drei echte Screenshots für Teilen-Dialog, unmittelbar geöffnetes Modell und nach Neustart: `build/share-e2e-iphone-proof/` sowie `build/share-e2e-ipad-proof/` mit Manifesten. Sichtprüfung der tatsächlichen Modellaufnahmen durchgeführt.
- Zusammengefasste und bytegenau bestätigte Ergebnisse: `build/share-e2e-results.json`. Ergänzende Speicherprüfung: `build/share-e2e-storage-proof.json` und `build/share-e2e-ipad-storage-proof.json`.

### Tatsächlich korrigiert

Der erste Versuch mit `CODE_SIGNING_ALLOWED=NO` konnte die Erweiterung starten, aber deren App-Gruppen-Eingang war nicht verfügbar. Dieser Befund war ein Fehler der Testkonfiguration und kein nachgewiesener Fehler des Store-Pakets. Mit `CODE_SIGNING_ALLOWED=YES CODE_SIGN_IDENTITY=-` bettet Xcode die simulierten Gruppenrechte ein; der gemeinsame Container ist registriert und der vollständige Weg funktioniert. Die Store-IPA enthielt die korrekten Gruppenrechte bereits gemäß separater Paketprüfung.

Ein dauerhafter UI-Regressionstest `testSTLShareFromFiles`, eine nicht vorimportierende Testdatei-Vorbereitung und `scripts/test-share-flow.sh` sichern diesen Ablauf für künftige Prüfungen. Der Test berücksichtigt iPhone-Tab-Leiste und iPad-Seitenleiste. Keine Produktionsdatei und keine Abhängigkeit geändert. Bestehende Simulatoren wurden für die Tests verwendet; keiner der anderen Simulatoren heruntergefahren oder gelöscht.

Die vorherigen Ressourcenprobleme und Testgrenzen sind nachfolgend als Verlauf erhalten. Physische Geräte und andere Quell-Apps wurden durch diese Simulatorprüfung nicht separat getestet.

## Nachprüfung 27. November 2026: Bambu-3MF und STL-Teilen

- 14 vorhandene echte Bambu-Dateien mit der unveränderten Swift-Importimplementierung geprüft: sieben gelesen, sieben erreichen die dokumentierte Ressourcengrenze. Keine unerwarteten Parserfehler. Rohprotokoll: build/recheck-bambu-corpus.log; ausgewertete Ergebnisse: build/recheck-bambu-results.json. Im ersten Protokoll heißen fünf Segmentlimit-Ablehnungen noch FAILED; sie enthalten ausdrücklich die erwartete Meldung „mehr als drei Millionen Drucksegmente“ und sind im JSON korrekt als RESOURCE_LIMIT getrennt. Die Prüfskripte klassifizieren jetzt beide vorhandenen Grenzen.
- Erfolgreich: Projekt und geslicte Datei für kurz-rot-schwarz-03, kurz-weiss-schwarz-02, lang-pink-weiss-01 sowie Projekt kurz-schwarz-08. Rot/schwarz, weiß/schwarz und pink/weiß jeweils zwei Farben; schwarz einfarbig. Bis 594.432 Dreiecke und acht Teile im geprüften schwarzen Projekt. Geslicte erfolgreiche Beispiele: 142 Schichten und 783.380 bis 1.174.139 Extrusionssegmente.
- Grenzen: Beide vollständigen Standardfarben-Sammelprojekte überschreiten drei Millionen ausgegebene/bemalte Flächen. Die geslicte schwarze Achtfachplatte sowie vier SnapKey-25-Sammelplatten überschreiten drei Millionen Drucksegmente. Diese sieben Dateien können aktuell nicht vollständig dargestellt werden; sie werden mit verständlicher Fehlermeldung abgewiesen. Nicht als erfolgreich geöffnet zählen.
- iOS-App, Erweiterung und Testtargets erneut erfolgreich kompiliert: build/recheck-build-final.log (TEST BUILD SUCCEEDED). Der aktualisierte Korpus-Prüfer trennt beim Nachlauf eines normalen Projekts und einer zu großen G-Code-Platte erfolgreich READ / RESOURCE_LIMIT, keine unerwarteten Fehler: build/recheck-corpus-classification.log.
- Erneut zwölf native Regressionen bestanden: build/recheck-native-final-2026-11-27.log. Neu ist testSharedUppercaseSTLOpensAndRemainsInLibrary: .STL mit Großbuchstaben durch dieselbe App-Gruppe und denselben Importlink übergeben, temporäre Quelle gelöscht, Bytes und Geometrie in der Bibliothek geprüft, erneutes Öffnen sowie wiederholte Übergabe ohne Duplikat geprüft.
- Teilen-Erweiterung registriert weiterhin Dateianhänge bis zwölf Stück. STL-Erkennung erfolgt unabhängig von Groß-/Kleinschreibung. Keine Produktionsänderung in diesem Durchlauf; die bestehende App-Store-Einreichung wird nicht geändert.
- Erneuter System-UI-Nachweis ausdrücklich **nicht abgeschlossen**: iPhone-Teststart hing vor der Testausführung; ein Neustart nur dieses eigenen Simulators half nicht. iPad-Start meldete unzureichende Systemressourcen (maxUserProcs 2666, laufend 2424, erforderliche Reserve 266). Auch der nach Freigabe des eigenen iPhone-Simulators gestartete iPad-Versuch erreichte keine Testausführung. Die Build-/Teststartprotokolle liegen unter build/recheck-files-*.log. Kein tatsächlicher Klick im Teilen-Dialog wird daraus als bestanden abgeleitet. Der erfolgreiche echte Dateien→Teilen→Haupt-App-Test vom 22. November bleibt unten separat dokumentiert.
- Beide eigenen Testsimulatoren wieder heruntergefahren; andere Simulatoren und fremde Testläufe unverändert.

Wiederholbarer breiter Bambu-Test: `python3 scripts/verify-bambu-corpus.py`; optionale absolute Dateipfade ersetzen die lokale Standardauswahl. Keine neuen Abhängigkeiten; Originaldateien werden nur gelesen.

## Aktueller Stand: 1.0 (3), App Store zur Prüfung eingereicht

Live-Abgleich am 25. November 2026 um 14:00 Uhr: App-Store-Version 1.0, Build 3, **WAITING_FOR_REVIEW**, Freigabe **AFTER_APPROVAL**. Apple bestätigt die erfolgreiche Einreichung um 13:59:56 Uhr. Noch nicht von Apple freigegeben und noch nicht öffentlich im Store verfügbar. Maschinenlesbarer Nachweis: build/store-submission-status.json.

- Deutschland als Preisbasis, Kundenpreis **0,99 EUR**; übrige Länder automatisch umgerechnet. Preis und sechs vollständig verarbeitete Screenshots über JWT zurückgelesen: build/store-preflight.json.
- Drei echte iPhone-Aufnahmen (1206 × 2622) und drei iPad-Aufnahmen (2064 × 2752), Original-Demomodell, Vollbild und Drahtgitter. Alle von Apple mit assetDeliveryState COMPLETE bestätigt. Keine fremden Produktbilder oder Modelllizenzen benötigt.
- Deutsche Beschreibung, Material-/Dateigrenzen, Support, Datenschutz, Kategorien Grafik & Design / Dienstprogramme, Altersangaben, Inhaltsrechte und private Review-Kontaktdaten vollständig hinterlegt. Kein Demo-Konto erforderlich.
- Datenschutzlabel DATA_NOT_COLLECTED veröffentlicht und zurückgelesen. Öffentliche Datenschutzerklärung und Support unter https://pixelpuxel.github.io/STLViewer-Support/ erfolgreich mit HTTP 200 geprüft. Öffentlicher Kontakt ausschließlich stlviewer@post.schreiber.info.
- Beide neuen China-Pflichtformulare SECURITYASF395E und AIGENERATEFD1DE wahrheitsgemäß mit NO beantwortet. Live-Status jeweils COLLECTED_VERIFY_NOT_NECESSARY. Kein KI-Dienst, kein verschlüsseltes Messaging, keine serverseitige Inhaltsverteilung. Einmalige Compliance-Einrichtung über geschützte Apple-Sitzung; finale Review-Einreichung und Preis/Build/Status über JWT.
- Elf native Import-/Handoff-Regressionsprüfungen und elf XCTest-Unit-Tests bestanden. Neuer iPhone-UI-Test für Modell, Vollbild, Drahtgitter, Oben-Ansicht und Datenschutzlink bestanden: build/AppStore-iPhone.xcresult, build/store-iphone-tests.log.
- Derselbe App-Store-UI-Test auf iPad Pro 13 M5 bestanden (28,5 Sekunden): build/AppStore-iPad.xcresult, build/store-ipad-tests.log. Breites Layout, Vollbild und sichtbare Datenschutzverknüpfung anhand der tatsächlichen Simulator-Aufnahmen geprüft.
- Signiertes Release-Archiv build/STLViewer-3.xcarchive und IPA build/export-3/STLViewer.ipa erfolgreich geprüft. Version/Build, Distributionsprofile, gültige Codesignaturen, get-task-allow=false, iPhone+iPad, Icon ohne Alpha und übereinstimmende App-Gruppen samt Teilen-Erweiterung bestätigt.
- Upload 3 nach ausdrücklicher Apple-Erfolgsmeldung verarbeitet: VALID / IN_BETA_TESTING, usesNonExemptEncryption=false, vorgesehener interner Testerzugang bestätigt. Der lokale altool-Resume-Datei-Fehler trat erst nach erfolgreichem Transfer auf; kein doppelter Upload. Eng begrenzter Workaround in fastlane/upload_result.rb, fünf Regressionen bestanden.
- Nachgelagerte Fastfile-Syntaxprüfung bestanden. Keine neuen Abhängigkeiten.

Prüfgrenzen: Physische Geräte und echter Apple Pencil weiterhin nicht hardwaregetreu getestet. Der tatsächliche Teilen-Wechsel aus Dateien wurde für Build 2 auf dem iPhone geprüft; Build 3 verändert diesen Code nicht. iPad-UI wurde jetzt erneut erfolgreich geprüft, der vollständige iPad-Teilen-Wechsel bleibt separat zu prüfen. Apple entscheidet erst im Review über die endgültige Richtlinienkonformität; insbesondere ist der automatische Wechsel aus einer Share Extension nicht verbindlich zugesichert. Dateien bleiben bei blockiertem Wechsel gespeichert und werden beim nächsten normalen App-Start übernommen.

## Archiv: Prüfstand Build 2

Build 2 ist seit dem 22. November 2026, 11:00:36 Uhr intern in TestFlight installierbar. Upload um 10:57:44 Uhr von Apple bestätigt. Live: processingState=VALID, internalBuildState=IN_BETA_TESTING, externalBuildState=READY_FOR_BETA_SUBMISSION, usesNonExemptEncryption=false, vorgesehener interner Testerzugang verifiziert. Keine externe Beta-Prüfung für diesen Zugang erforderlich; bestehende Einladung aus Build 1 bleibt gültig.

### Geändert und geprüft

- Teilen speichert vollständige Dateibatches samt gemeinsam ausgewählten OBJ-/MTL-Begleitdateien dauerhaft in der eigenen lokalen App-Gruppe; keine Dateiübertragung ins Internet.
- Ein Link mit zufälliger Batch-ID öffnet automatisch die Haupt-App. Anschließend atomare Übernahme in Dokumente/Modelle, Löschen des Eingangs erst nach erfolgreicher Kopie, wiederholte Links ohne doppelte Datei. Manueller App-Start übernimmt ebenfalls noch wartende Eingänge.
- iPhone-Simulator iOS 26.5: tatsächliches Teilen aus Apples Dateien-App → STL Viewer wechselt automatisch in die Haupt-App und zeigt Teilen-Pruefung.stl. Nach vollständigem Beenden/Neustart steht das Modell weiterhin unter Deine Modelle und lässt sich erneut mit korrekter Geometrie öffnen. Auch OBJ aus dem eigenen Share-Sheet erfolgreich dauerhaft übernommen.
- Screenshot: build/share-from-files.png, vor dem Upload gezeigt. Die dortige Singularanzeige „1 Dreiecke“ wurde anschließend zu „1 Dreieck“ korrigiert.
- Elf native Importregressionen bestanden; zusätzlich elf XCTest-Tests auf dem iPhone bestanden, null Fehler, 17,5 Sekunden Testausführung. Neue Prüfungen: Übernahme nach Löschen des temporären Erweiterungsspeichers, erhaltene MTL-Farbe, idempotenter Link, Ablehnung ungültiger Links und Pfadtraversierung. Ergebnis: build/Share-Unit.xcresult und build/share-unit-ios.log.
- Release-Archiv build/STLViewer-2.xcarchive und App-Store-IPA build/export-2/STLViewer.ipa erfolgreich. IPA-Prüfer bestätigt Version/Build, Signaturen, Distributionsprofile, get-task-allow=false, iPhone+iPad, Icon ohne Alpha, Teilen-Erweiterung, URL-Schema und exakt dieselbe App-Gruppe in beiden signierten Entitlements und Profilen.
- Einmalige App-Gruppen-Einrichtung mit bereits gültiger Sitzung, ohne neue Anmeldung. Signierprofile, Release-Upload und abschließende TestFlight-Prüfung mit JWT. Der API-Releaseweg wurde dabei um den korrekten öffentlichen Update-Aufruf für bereits vorhandene Build-Notizen repariert.

### Prüfgrenzen

Der erneute manuelle iPad-Teilentest konnte in diesem Durchlauf nicht abgeschlossen werden. Der dedizierte iPad-Simulator blieb bei der CoreLocation-Datenmigration hängen und lieferte beim App-Start später „No such process“. Auch der erneute Start des zuvor geprüften iPad-Simulators schloss die App-Installation nicht rechtzeitig ab. Diese Versuche sind ausdrücklich kein bestandener UI-Test für Build 2. Die erfolgreiche breite iPad-Oberfläche, Gesten und Dateiimport-Prüfung von Build 1 bleiben unten dokumentiert. Der vollständige neue Teilen-Ablauf wurde auf dem iPhone geprüft. Echte iPhone-/iPad-Hardware und Apple Pencil stehen weiterhin für den Nutzertest aus.

Das automatische Öffnen aus einer Share Extension verwendet einen funktionierenden, von Apple nicht verbindlich zugesicherten Responder-Aufruf. Falls ein System oder eine Quell-App den Wechsel verweigert, bleibt die Datei dauerhaft gespeichert und wird beim nächsten normalen App-Start übernommen. Details und Quelle: design.md.

## Archiv: Prüfstand Build 1

Version 1.0, Build 1. Native App für iPhone und iPad einschließlich eigener Teilen-Erweiterung. Die App ist intern über TestFlight verfügbar.

### Erfolgreich geprüft

- Simulator-Build sowie signiertes Release-Archiv und App-Store-IPA erfolgreich.
- Neun Regressionstests der Swift-Importimplementierung auf macOS bestanden: ASCII-/Binary-STL, OBJ-Farben/Indizes/Polygone, G-Code-Modi/Retraktionen/Werkzeuge/Bögen, kompakter G-Code und Zoll, Bambu-Flächenunterteilung, Vollkreise/ungültige Koordinaten, Transformationsreihenfolge, 3MF-Komponenten/Farben/ZIP-Prüfsummen sowie echte Bambu-Referenzdateien.
- Dieselben neun XCTest-Unit-Tests auf dem iPad bestanden. Echtes Bambu-Projekt und geslictes Archiv dort in 19,5 Sekunden geprüft.
- Abschließender iPad-UI-Test `testDemoGesturesFullscreenAndImporterPresentation` bestanden: Demo laden, drehen, pinchen, Vollbild öffnen/schließen, Oben-Ansicht und Präsentation des Dateiimports (134,9 Sekunden). Der System-Dateidialog ist eine entfernte UI-Service-Ansicht; dessen innere Steuerelemente werden nicht zuverlässig im AX-Baum der Haupt-App exponiert.
- Manueller iPad-Import: `Pruefmodell.obj` aus Dateien → Auf meinem iPad → STL Viewer erfolgreich mit Farben geöffnet und in der Bibliothek erhalten.
- Teilen-Erweiterung auf dem iPad sichtbar geprüft: farbiges Cyber-Knoten.obj nach Senden an → STL Viewer geladen, eigene 3D-Ansicht mit Drahtgitter/Reset/Maßen und Fertig sichtbar. Screenshot: build/ipad-share-preview.png.
- iPhone-Sichtprüfung: Hauptansicht mit farbigem Modell, angepasstem Header, Canvas und Werkzeugen darunter sichtbar geprüft. Screenshot: build/iphone-viewer-final.png. Der automatische iPhone-UI-Teststarter hing im Simulator; dieser Durchlauf wird ausdrücklich nicht als bestanden gewertet.
- Echtes Bambu-Projekt: 222.912 Dreiecke, drei Teile, 210,0 × 97,1 × 28,0 mm.
- Echter Bambu-G-Code: 142 Schichten, 152 Pfadgruppen, 1.174.139 Extrusionssegmente nach Parseroptimierung. Ungefähr 6,2 Sekunden CPU-Zeit auf dem Entwicklungsrechner; reale Dauer wegen paralleler Systemlast länger.
- Endgültiges Archiv: build/STLViewer-release.xcarchive.
- Endgültige IPA: build/export-release/STLViewer.ipa, geprüft durch scripts/verify-ipa.py.
- Bundle-/Versionswerte, iPhone/iPad-Gerätefamilie, Viewer-Dateitypen, App-Store-Profile für Haupt-App/Erweiterung, get-task-allow=false, erwartete Entitlements, gültige Codesignaturen, Icon ohne Alpha, Privacy Manifest bestätigt.
- Bundle-IDs und App-Store-Signierprofile bei Apple registriert. Private Profile liegen außerhalb des Quellbaums.

### Noch offen

- Physischer Apple Pencil kann im Simulator nicht hardwaregetreu geprüft werden. Pencil-Pan-Gesten sind im Code ausdrücklich zugelassen.

### Live bestätigte TestFlight-Auslieferung

- App-Datensatz angelegt; einmalige Sitzung erneuert und interner Teamtester eingerichtet.
- Upload am 22. November 2026, 10:24:28 Uhr lokal, von Apple erfolgreich bestätigt.
- Live-Abgleich um 10:28:37 Uhr: Version 1.0, Build 1, processingState VALID, internalBuildState IN_BETA_TESTING, externalBuildState READY_FOR_BETA_SUBMISSION.
- usesNonExemptEncryption=false; weder interner noch externer Zustand meldet fehlende Export-Compliance.
- Interne Gruppe „Interne Tester“ mit hasAccessToAllBuilds=true und vorgesehenem privat konfiguriertem Tester verifiziert. Keine externe Beta-Prüfung für diesen internen Zugang erforderlich.
- Einladung um 10:28:45 Uhr über POST /v1/betaTesterInvitations angefordert und von Apple mit HTTP 201 bestätigt. Die Zustellung in den Posteingang ist damit nicht separat nachgewiesen.
- Die Abschlussprüfung, Testgruppenprüfung und Einladung liefen mit dem vorhandenen API-Schlüssel (JWT). Die einmalige interne Tester-Anlage nutzte die bereits bestätigte Apple-Sitzung, weil bulkBetaTesterAssignments ausschließlich im Sitzungs-API existiert.

### Künftige Releases

Nutzerpräferenz im Workspace-AGENTS.md gespeichert. `fastlane/run beta` verwendet ausschließlich JWT für Upload, Status, Signierprofile, Compliance und die bestehende interne Testgruppe. Keine automatische Apple-ID-/Passkey-/2FA-Anmeldung im regulären Releaseweg. `status`, `prepare_testers`, `finish` und `invite` sind ebenfalls API-basiert. Die einmalige `bootstrap_testers`-Lane ist ausdrücklich getrennt.

Fastfile-Syntax und Lane-Laden geprüft; erneuter nativer Importtestlauf: neun Tests bestanden. Die API-Lanes für Status, Abschluss und Einladung sind live erfolgreich ausgeführt. Die neue zusammengefasste beta-Lane wurde nicht mit einem zusätzlichen unveränderten Build erneut hochgeladen; Archiv, Paketprüfung und Upload wurden für Build 1 bereits einzeln erfolgreich ausgeführt.

OBJ-/3MF-Bildtexturen und kombinierte Materialgruppen sind in dieser Version noch nicht vollständig unterstützt; die App zeigt hierzu Hinweise. Material-/Vertexfarben sowie Bambu-Filamentfarben und rekursiv unterteilte Malflächen werden unterstützt.


## 4. Dezember 2026 – Stützen und G-Code-Export

Tatsächliche Änderungen: MeshPart trägt die Support-Klassifikation; GCodeReader erkennt Bambu-FEATURE sowie ältere TYPE-Rollen und trennt Support-/Modellpfade innerhalb einer Schicht. SceneKit verbindet Stützen- und Schichtfilter; VoiceOver erhält die sichtbare Gruppenzahl. Neuer Schalter „Stützen anzeigen“. Neuer FileDocument-Dateiexport für originale G-Code-Dateien und die ausgewählte 3MF-Druckplatte. Originalbytes werden weder aus der Vorschaugeometrie rekonstruiert noch durch Sichtbarkeitsfilter verändert. Import-/Plattenwechsel sind gegen verspätete asynchrone Ergebnisse geschützt.

Prüfungen:
- 16 native Import-/Parser-/Exportregressionen bestanden, einschließlich vorhandener realer Bambu-Projekt-/Slicing-Archive; 22 XCTest-Unit-Tests bestanden (build/support-unit.log).
- iPhone: build/Support-UI-Final-0.xcresult vollständig erfolgreich. Synthetisches Mehrplatten-3MF aus Bibliothek geöffnet, Platte gewählt, Stützen ein/aus, erwartete sichtbare Gruppen, echter iOS-Dateiexport und Schließen des Dialogs.
- iPad: build/Support-UI-iPad-Verified.xcresult vollständig erfolgreich, gleicher Ablauf einschließlich Zielordnerwahl in Dateien. Auf beiden Geräten exportierte plate_1.gcode hostseitig bytegleich mit Metadata/plate_1.gcode aus dem 3MF, auch mit ausgeblendeten Stützen.
- Screenshot-Anhänge: build/support-final-proof und build/support-ipad-verified-proof; aktuelle Oberfläche geprüft und vor Upload gezeigt (iPhone). Der erste iPad-Neulauf auf dem vorher benutzten Simulator hing vor Teststart; nur eigener xcodebuild-Prozess abgebrochen, kein fremder Simulator oder globaler Dienst zurückgesetzt. Erfolgreicher Lauf auf anderem bereits gestarteten iPad.
- Release 1.0.1 (6) archiviert/exportiert und IPA geprüft: Distribution, get-task-allow=false, iPhone+iPad, App-Gruppe/Share Extension, Dokumenttypen/ZIP und Icon gültig. API-Upload erfolgreich, Apple-Verarbeitung/Testerprüfung anschließend über wait_current_build.

Noch nicht enthalten: lokale Bambu-Slicing-Engine und Kontodruck. Explizite Nutzerfreigabe für AGPL-Quellcodebereitstellung und C++-Abhängigkeiten dokumentiert in Slicing/README.md. Boost und TBB als echte iOS-Archive gebaut, keine Engine im App-Bundle und keine Druckbefehle gesendet. Kein Cloud-Slicer, keine geänderte Datenschutzerklärung erforderlich. Kein spezifischer H2C/H2D/X1C/X2D-Hardwaretest.

API-Abschluss: 4. Dezember 2026, 18:48:37 CET. TESTFLIGHT_STATE: version=1.0.1, build=6, processing=VALID, internal=READY_FOR_BETA_TESTING, external=READY_FOR_BETA_SUBMISSION, usesNonExemptEncryption=false, testerVerified=true. Interner Zugriff bestätigt; kein neuer externer Review beantragt. Sicherer Ergebnisdatensatz: build/testflight-build-6.json. Keine App-Store-Veröffentlichung dieser Änderung beantragt.


## 5. Dezember 2026 – eingebetteter lokaler Bambu-FFF-Kern

Implementiert: echte native iOS-/Simulator-arm64-Portierung des Bambu-Studio-Kerns, Revision `23a33758933e712c6041e1f8f135f7d6b50004aa`. Keine Serververarbeitung. Der direkte native 3MF-Import erhält Projektkonfiguration, Volumina und Bemalung; Plattenauswahl mit lokalen Druckkoordinaten, Druckflächenwahl, Fortschritt, Abbruch, dauerhafte G-Code-Datei, Vorschau/Ansichtswechsel und vollständiger Export sind verbunden. Standardprofile H2C, H2D, X1 Carbon, X2D sind offline enthalten. Lizenztexte und öffentlicher Quellcode sind aus der App zugänglich.

Nachweise:
- `build/Local-Slicing-Release-Units-2.xcresult`: 29 Tests, keine Fehler. Echte Bambu-Projekt- und geslicte Referenzdatei erneut mit dem eingebetteten Kern geslicet; mehrere Filamentfarben erhalten und Originalbytes unverändert. Zusätzlich vier Druckermodelle, echte Stützpfade, Abbruch, Mehrplatten-Koordinaten und Speicherung/Export geprüft. Die privaten Referenzen wurden nur in den Simulator kopiert und nicht veröffentlicht.
- `build/Local-Slicing-iPhone-3.xcresult` und `build/Local-Slicing-iPad.xcresult`: je ein vollständiger UI-Test erfolgreich: 3MF öffnen → lokal slicen → Vorschau → Stützen umschalten → App-Neustart → gespeichertes Ergebnis wieder öffnen. Screenshots unter `build/local-slicing-iphone-verified-proof` und `build/local-slicing-ipad-verified-proof`.
- Die UI-Prüfung deckte ein zunächst leeres Slicing-Sheet auf. Die Präsentation wurde auf `sheet(item:)` mit unveränderlicher Quell-URL umgestellt; anschließende Tests auf beiden Geräteklassen erfolgreich.
- Gerätelib und App für iOS tatsächlich gebaut; kein macOS-Archiv als Ersatz. Desktop-Prozessausführung und proprietäres macOS-Netzwerkmodul nicht eingebunden. MD5-Prüfsummen verwenden CommonCrypto; keine neue nicht befreite Verschlüsselung.
- Öffentlicher entsprechender Quellcode: https://github.com/pixelpuxel/STLViewer-iOS, einschließlich Plattformanpassungen, gepinnter Abhängigkeiten und Bauanleitung. Runtime-Dateien sind über `SOURCE_MANIFEST.json` mit dem Workspace verglichen. Öffentlicher Commit-Kontakt ausschließlich `stlviewer@post.schreiber.info`.

Grenzen: kein physischer Drucktest. Bambu-Konto-Druckversand ist nicht implementiert, da die akzeptierte mobile App-Identität/Signatur bzw. offizielle SDK-Freigabe fehlt. Eine konkrete Anfrage liegt ungesendet unter `docs/bambu-mobile-integration-request.txt`. Keine fremden proprietären Schlüssel übernommen, kein LAN-Wechsel und kein Cloud-Slicing als Ersatz.

TestFlight wird erst nach Live-VALID, aufgelöster Compliance und bestätigtem internem Testerzugang als ausgeliefert dokumentiert.


### Auslieferung bestätigt, 5. Dezember 2026, 09:58 MEZ

Version **1.0.1 (7)** wurde über den vorhandenen JWT-Fastlane-Ablauf archiviert, distribution-signiert und hochgeladen. IPA-Prüfung einschließlich App/Share-Extension, App-Gruppe, get-task-allow=false, Icons, iPhone/iPad, nativem Engine-Versionsstring, Profilen und Lizenzen erfolgreich. Arm64-Mach-O im finalen IPA meldet Plattform iOS (2), nicht macOS oder Simulator. Archiv und Export: `build/STLViewer-7.xcarchive`, `build/export-7/STLViewer.ipa`.

Live-Antwort von Apple: `processing=VALID`, `internal=IN_BETA_TESTING`, `external=READY_FOR_BETA_SUBMISSION`, `usesNonExemptEncryption=false`, `testerVerified=true`. Compliance in Build und Beta-Detail aufgelöst. Die vorhandene interne Gruppe samt vorgesehenem Tester wurde erneut bestätigt; keine neue Einladung erforderlich. Externe Beta-Prüfung wurde nicht beantragt. Nachweis: `build/slicing-testflight-final-state.log`.

Öffentlicher Quellcode-Tag: https://github.com/pixelpuxel/STLViewer-iOS/tree/v1.0.1-build.7 . 102 Laufzeit-/Portierungsdateien wurden per SHA-256 gegen `SOURCE_MANIFEST.json` abgeglichen. Der Release-Tag enthält keine Signierschlüssel, privaten Kontakte, Nutzerdateien oder Binärbibliotheken.

## 5. Dezember 2026 – STL/OBJ, Slicer-Einstellungen und Bambu-Konto

Neu: STL, OBJ und OBJ-ZIP verwenden die tatsächliche, unverändert skalierte Viewer-Geometrie als temporäre binäre STL für den nativen Kern. Zentrierung auf Druckbett/Z=0, Bauraumprüfung, dauerhafte G-Code-Datei und Vorschau/Export. Der Einstieg „Modell slicen“ liegt außerhalb des scrollbaren Werkzeugbereichs; auch der eigentliche Startknopf ist im Slicing-Fenster dauerhaft am unteren Rand erreichbar.

Die eigene Einstellungsseite enthält 664 verfügbare FFF-Parameter aus dem echten Bambu-Konfigurationskatalog. Suche, Kategorien, deutsche Beschriftungen/Hilfe, Auswahl-/Bool-/Zahlwerte und komplexe Listen/G-Code sind abgebildet. Eigene Abweichungen bleiben lokal und werden beim Slicen nativ validiert. Der UI-Test prüft die Speicherung einer geänderten Schichthöhe; ein Funktionstest prüft die dadurch tatsächlich geänderte Schichtzahl sowie Ablehnung einer negativen Schichthöhe. Standard-Enum-Listen ohne initialisierten Instanz-Mappingzeiger verursachten zunächst einen Absturz der Katalogansicht; die Serialisierung verwendet jetzt die maßgebliche Definitionszuordnung. Ein Regressionstest lädt explizit den profilunabhängigen Katalog.

`build/Mesh-Slicing-iPhone-2.xcresult`: 36 Funktionstests erfolgreich, einschließlich echter Bambu-Referenzen, STL/OBJ/ZIP, Einstellungen und Cloud-Transport-/Sitzungszuständen. `build/Mesh-Slicing-iPhone-7.xcresult`: vollständiger UI-Test erfolgreich: Referenzprofil wählen, Einstellung bearbeiten/speichern, Bambu-Anmeldeformular öffnen und STL sowie OBJ tatsächlich slicen und als G-Code anzeigen. Aktuelle Screenshots unter `build/mesh-slicing-iphone-verified-proof`.

Optionaler Bambu-Zugang: direkte URLSession-Anmeldung per Passwort oder E-Mail-Code, Druckerliste, Kontoregion, Aktualisierung und Abmeldung; Sitzungstoken/Konto/Region ausschließlich gerätegebunden im iOS-Schlüsselbund. Transporttests verwenden kontrollierte HTTP-Antworten und prüfen insbesondere Verifikationspflicht, verweigerten Druckerabruf, abgelaufenen Token und Abmeldung. Keine Nutzer-Zugangsdaten waren lokal unter Bambu-Schlüsseln gespeichert. Daher ist die Live-Anmeldung in das Nutzerkonto ausdrücklich noch nicht bestätigt. Kein physischer Drucktest und kein Cloud-Druckauftrag. Die benötigte akzeptierte mobile Bambu-Identität für Druckversand fehlt weiterhin; die UI kennzeichnet dies.

Die bestehende öffentliche Datenschutzerklärung wurde um die optionale direkte Bambu-Datenübermittlung und lokale Schlüsselbundspeicherung ergänzt und live geprüft. Keine privaten Kontakte oder Zugangsdaten veröffentlicht. Es wird keine vollständige Desktop-Funktionsgleichheit behauptet; CAD-/Bemalungswerkzeuge, vollständiger AMS-Druckablauf und direkter Cloud-Versand bleiben außerhalb dieses geprüften Builds. Vor einer späteren App-Store-Einreichung sind die Datenangaben für die optionale Drittanbieter-Anmeldung erneut abzugleichen; die bisherige Store-Version enthält diese Funktion nicht.


iPad-Prüfung abgeschlossen: `build/Mesh-Slicing-iPad.xcresult`, vollständiger Einstellungen-/Bambu-Formular-/STL-/OBJ-Slicing-Ablauf erfolgreich (71,47 s). Screenshots unter `build/mesh-slicing-ipad-verified-proof`. iPhone-Prüfung 78,11 s. Kein echter Konto- oder Drucktest durch diese UI-Prüfung behauptet.

Releasepaket 1.0.1 (8): `build/STLViewer-8.xcarchive`, `build/export-8/STLViewer.ipa`. Distribution-Signatur, Haupt-App und Share-Extension, App-Gruppe, get-task-allow=false, Icons und iPhone/iPad geprüft. Finales Mach-O arm64/iOS-Plattform 2, native neue Einstellungsvalidierung und deutsche Bambu-Texte im IPA nachgewiesen. Private Referenzdateien sind nicht eingebunden. Öffentlicher Source-Tag: https://github.com/pixelpuxel/STLViewer-iOS/tree/v1.0.1-build.8 ; 105 Runtime-/Portierungsdateien per SHA-256 abgeglichen. Der Upload wurde von Apple bestätigt; Live-Freigabe/Compliance/Testerprüfung ist separat abzuschließen.


### TestFlight 1.0.1 (8) bestätigt – 5. Dezember 2026, 10:42 MEZ

Apple-Live-Status: `processing=VALID`, `internal=IN_BETA_TESTING`, `external=READY_FOR_BETA_SUBMISSION`, `usesNonExemptEncryption=false`, `testerVerified=true`. Compliance in Build und Beta-Detail aufgelöst; vorgesehener interner Tester in bestehender All-Builds-Gruppe bestätigt. Keine neue Einladung und keine Apple-ID-/2FA-Anmeldung benötigt. Externe Beta-Prüfung wurde nicht beantragt. Nachweis: `build/mesh-slicing-testflight-final-state.log`. Der neue Build ist damit intern installierbar. Kein kompletter Desktop-Ersatz und kein verfügbarer Cloud-Druck behauptet.


## 7. Dezember 2026 – erneute Prüfung des direkten Cloud-Drucks

Der Nutzer hat eine Integrations-E-Mail abgelehnt. Kein Versand und keine erneute Versandfreigabe angefordert. Die E-Mail war ein vorgeschlagener Klärungsweg, keine nachgewiesene technische Voraussetzung. Eine individuelle mobile Anbieterfreigabe darf nicht als bereits belegte zwingende Bedingung dargestellt werden.

Aktuell verifizierte technische Abhängigkeit: Open Bamboo Networking dokumentiert für Cloud-Print zusätzliche private Slicer-Signierdaten (Zertifikat, RSA-Schlüssel, Sperrliste), getrennt von der Kontoanmeldung. Die Dokumentation beschreibt außerdem eine Zurückweisung des eigenen Client-Namens durch die Cloud-Print-API. Hier wurden keine entsprechenden PEM-Dateien in den bestehenden Bambu-/Orca-Konfigurationsordnern und keine Bambu-Einträge im geschützten Credential-Speicher gefunden. Es wurden keine fremden Schlüssel heruntergeladen, extrahiert, protokolliert oder in die App eingebaut.

Primärquellen, am 7. Dezember geprüft:
- https://github.com/ClusterM/open-bamboo-networking/blob/master/README.md (Option B, zusätzliche Signierdaten und Client-Anforderung)
- https://github.com/ClusterM/open-bamboo-networking/releases (Signierdaten werden nicht mitgeliefert)
- https://github.com/SvenCarstensen/Orca-Slicer-Mobile (aktueller Nachfolger der iPad-Portierungsreferenz: Cloud-Upload/Start entfernt; Konto-/Gerätelesen weiterhin getrennt)

Ergebnis: weiter kein verifizierter vollständiger Cloud-Druckweg für STL Viewer; Kontoliste und lokales Slicing sind kein Nachweis funktionierenden Druckversands. Bei dieser Prüfung wurde kein Druck gestartet und keine App-Implementierung geändert. Daher kein neuer TestFlight-Build behauptet.


## 8. Dezember 2026 – DruckWerk-Referenz und native Netzwerkgrenze

Nutzerziel: DruckWerk-Vorgehensweise als unveränderte Referenz dokumentieren, App dagegen ohne eigenen Server/Relay betreiben. Markdown-Anleitung `docs/druckwerk-bambu-netzwerk-anleitung.md` erstellt; lokaler Skill `druckwerk-bambu-networking` installiert und mit quick_validate geprüft. Office-Textseite und SKILL.md wurden zurückgelesen und stimmen exakt mit lokalen Inhalten überein: https://office.schreiber.info/objects/4f4fc689-4818-4ea1-a0e6-adb7683a7ad2 . Ablage: KI Benutzer → Workflows und Skills.

DruckWerks bestehender Linux-Weg lädt das Originalmodul über dlsym; Sitzungs-/Zertifikats- und Startfunktionen sind im externen SDK implementiert. Die verfügbare Bridge ist nicht der Quellcode dieses SDKs. Keine neue Integrations-E-Mail nötig oder versendet. Kein Serverweg für STL Viewer implementiert.

`check-network-module-ios.py` prüft den echten Link gegen die Original-Agent-ABI ohne Ausführung. Originales lokal installiertes Netzwerkmodul: beide iOS-Plattformen abgewiesen, macOS-Mismatch reproduziert. Isolierte künstliche SDK-Fixtures werden jeweils nur für ihre eigene Zielplattform akzeptiert. Diese Fixtures implementieren keine Netzwerkfunktion und sind nicht Bestandteil der App. Zusätzlich enthält das Originalmodul macOS-Frameworkimporte (u.a. DiskArbitration/CoreServices/IOKit); die Arbeit ist keine reine CPU-/Dateinamenumstellung. Keine originalen Schlüssel, Token oder Nutzerkonfigurationen untersucht oder kopiert.

Die eigentliche native Cloud-SDK-Integration ist weiterhin nicht fertig. Die Prüfungen und Dokumentation sind kein Nachweis funktionierenden Druckversands, kein Testdruck und kein neuer App-Build. Vor einer Einbettung des unveränderten Original-SDKs fehlt ein iOS-taugliches Modul bzw. dessen baubarer Implementierungsquellcode; eine getrennte Protokollimplementierung wäre eigenständig zu entwickeln und zu prüfen.


## Erweiterung 8. Dezember 2026: native Druckpakete und Cloud-Status

- Originaler lokaler Bambu-Slicer erzeugt ein geslictes Druckpaket und eine separate Transportkonfiguration. Bytegenaue G-Code-/Metadatenprüfung, Speicherung und Wiederöffnung mit Rückrollen bei Fehlern. Unveränderte Originaldateien bleiben erhalten. Keine Quelle oder fremde Platte im erzeugten Druckpaket, kein ausführbarer G-Code in der separaten Konfiguration.
- Unterschiedliche Materialparameter bleiben auch bei mehr Materialplätzen als physischen Düsen erhalten. Fehlende Materialtypen/-farben und H2-Düsenwerte kommen aus dem effektiven Profil; keine erratene Hardwarezuordnung.
- Native direkte Bambu-REST-Anmeldung, Druckerliste, Kontoidentität sowie TLS-MQTT-Status/AMS ohne eigenen Server. Gemeinsame Kontositzung und Einstellungen für alle App-Fenster; verspätete Antworten dürfen nach Abmeldung oder Kontowechsel keine alte Sitzung wiederherstellen. Der Netzwerkcode sendet ausschließlich Statusanfragen und startet keinen Druck.
- 14 Host-Netzwerkverträge, 14 native Paketfälle einschließlich zweier privater echter Bambu-Dateien sowie 16 Import-Regressionen bestanden. Paketfälle sowohl direkt als auch nach nativer Inspektion im wiederverwendeten Prozess geprüft. Die privaten Dateien werden nicht veröffentlicht.
- Alle 46 Unit-Tests mit aktuellem App-Code bestanden auf iPhone 17 Pro / iOS 26.5 (22,3 Sekunden; build/native-print-package-current-iphone.log). Nachfolgender UI-Neustart dieses kombinierten Laufs hing im Simulator; dessen Ergebnisbundle ist unvollständig und wird nicht als erfolgreicher Gesamtlauf geführt. Die separate v4-LocalSlicer-Suite mit neun bestandenen Tests bleibt als vollständiges Ergebnisbundle vorhanden.
- Vollständiger aktueller UI-Test für Slicer-Einstellungen, Kontoformular sowie STL/OBJ bis zum erreichbaren Paketexport bestanden (66,3 Sekunden): build/Native-Print-Package-UI-Continuous.xcresult. Frische Screenshots von Paketexport und gespeicherter Schichthöhe exportiert, visuell geprüft und gezeigt. Korrigiert wurde der Testscroll in der Randfläche, weil ein mittiger Wisch den Schichtregler bediente. Der erfolgreiche Ablauf wechselt Quelldateien ohne erneuten Prozessstart; Speichern/Wiederöffnung separat nativ geprüft.
- Neue iPad-Boots scheiterten an launchd_sim/Session-Bindung. Deshalb kein behaupteter neuer iPad-UI-Erfolg. Reales iPad, Apple Pencil, Live-Bambu-Konto und physischer Druck nicht geprüft.
- Release 1.0.1 (11) erfolgreich archiviert, exportiert und verifiziert: App/Share-Extension signiert, passende App-Gruppe, iPhone/iPad, keine Debug-Berechtigung, native Transportkonfiguration im ausführbaren App-Code, kein experimentelles oder proprietäres Netzwerkmodul im IPA.
- Öffentlicher AGPL-Quellcode mit 111 abgeglichenen Laufzeit-/Builddateien und anonymisierten Tests veröffentlicht: Tag v1.0.1-build.11 im Repository pixelpuxel/STLViewer-iOS. Private Simulatorpfade, Referenzdateien, Signierung und Zugangsdaten ausgeschlossen.

Prüfgrenze: Cloud-Druckstart fehlt weiterhin. Der ausgeführte private macOS-SDK-Adapter erreichte die Originalinitialisierung, wurde dort jedoch wegen einer Integritätsprüfung abgelehnt. Ein weiterer unveränderter Linux-SDK-Weg über einen JIT-freien lokalen Interpreter ist ein Prototyp; nur Linux-Hello-World wurde bisher tatsächlich im iOS-Simulator ausgeführt. Details in docs/native-bambu-network.md. Kein Serverweg, keine Integrations-E-Mail und kein erfolgreicher physischer Druck werden behauptet. TestFlight-Verfügbarkeit wird gesondert nach Live-Verifikation dokumentiert.

TestFlight live bestätigt am 8. Dezember 2026, 13:41:47 Uhr: 1.0.1 (11), VALID / IN_BETA_TESTING, usesNonExemptEncryption=false und vorgesehener interner Testerzugang bestätigt. Upload erfolgreich um 13:39:45 Uhr. Maschinenlesbar: build/testflight-build-11.json. Keine App-Store-Einreichung dieses Builds ausgelöst.

Weitere lokale SDK-Prüfung am 8. Dezember: unverändertes Linux-Modul über JIT-freien Blink-Interpreter im iOS-Simulator geladen, Originalagent erzeugt. Nach Behebung der Gastseitengröße und gezielter Wake-Signalbehandlung kehrt ein eingebetteter Host nach zweimal Linux-Hello-World und Agent-Erzeugung zurück. Reproduzierbarer Quellversuch unter Networking/RuntimePrototype; nicht im App-Build enthalten. Der frühere Hinweis auf ein zwingend fehlendes iOS-SDK-Artefakt beschreibt daher nicht mehr alle technischen Möglichkeiten. App-Isolation, Kontositzung, Verteilung und vollständiger Drucktransport bleiben offen. Support-/Datenschutzseiten zu Build 11 live geprüft (Direktstatus, Material-/Druckpaketablage); veröffentlichter Support-Commit 73b83cf.

Reproduzierbarer RuntimePrototype-Neubau für iPhoneOS und iOS-Simulator erfolgreich. Optimierter Simulatorlauf: zwei Linux-Rückgaben sowie Originalagent-Erzeugung und Host-Rückgabe bestanden, 114,50 Sekunden. Öffentlicher Zusatzstand e9266dd; Tag v1.0.1-build.11 und sämtliche 111 Dateien des App-Quellmanifests bleiben unverändert. Dieses Experiment ist weiterhin nicht in die App integriert.


## Korrektur E-Mail-Code-Anmeldung, 8. Dezember 2026

Der Nutzer erhielt den Bambu-Code per E-Mail, während die App einen Datenformatfehler meldete und das Code-Feld nicht anbot. Die API-Verarbeitung hatte auch für Versandbestätigungen zwingend ein JSON-Objekt verlangt. Der rohe Antwortinhalt der betroffenen Nutzeranfrage wurde nicht erfasst; Tests reproduzieren den Fehler mit erfolgreicher leerer Antwort.

Die Code-Anfrage akzeptiert nun leere/Whitespace-200-/204-Bestätigungen sowie die eng begrenzten Bestätigungsformen success/ok, JSON-String und null. JSON-Fehler, nicht erfolgreiche HTTP-Status und explizite Bambu-Ablehnungen bleiben Fehler. Anmeldung und Druckerliste verlangen weiterhin richtige JSON-Daten; eine leere Loginantwort erzeugt keine Sitzung. Die Sitzung wird erst nach Token, Druckerliste und Kontoidentität gespeichert.

„Vorhandenen Code eingeben“ öffnet das Feld ohne erneute Code-Anforderung und löscht den alten Anzeigefehler. Der bereits empfangene Code kann so verwendet werden. Tastatur-Fertig und interaktives Schließen erleichtern das Erreichen der Bestätigung. Der Titel der Kontoseite steht auf dem iPhone vollständig in der Navigationsleiste.

19 native Host-Verträge bestanden, darunter 13 Cloud-/Anmeldungstests. Dieselben 13 Cloud-Tests bestanden im iPhone-Simulator. Ein erster UI-Test konnte den Button hinter der Bildschirmtastatur nicht erreichen; nach der Tastaturverbesserung bestand der vollständige Eingabeablauf. Es wurde keine echte Code-E-Mail, Anmeldung oder Druckaktion ausgelöst. Die endgültige UI-Aufnahme und TestFlight-Verfügbarkeit werden separat nach Live-Verifikation dokumentiert.

Abschließender UI-Test mit vollständigem Navigationstitel bestanden: build/Bambu-Code-Entry-Release-iPhone.xcresult (24,5 Sekunden). Frische Aufnahme mit Testadresse und synthetischem Code exportiert, visuell geprüft und gezeigt. Formatierte Anführungszeichen in den TestFlight-Notizen verhinderten zuerst Fastlanes eigene Auswertung trotz gültiger Ruby-Syntax; nach Entfernung dieser Anführungszeichen wurde der tatsächliche Fastlane-Lader erfolgreich geprüft. Kein Upload wurde durch den fehlgeschlagenen Aufruf gestartet.

Release-Build 13 ist erfolgreich signiert, archiviert, exportiert und verifiziert (14:37:46 Uhr): iPhone/iPad, Share Extension, App-Gruppe, keine Debug-Berechtigung. Der erwartete Code-Eingabe-Button ist im ausführbaren IPA vorhanden; experimentelle SDK-/Interpretermodule sind nicht enthalten. Build 12 wurde wegen Xcodes kurzer Buildsettings-Timeouts nicht archiviert oder hochgeladen. Die CLI nutzt nun standardmäßig 120 Sekunden und einen Versuch für diese Abfrage; der erneute Release-Bau als 13 bestand.

TestFlight-Bereitstellung am 8. Dezember 2026 um 14:42:11 Uhr live bestätigt: 1.0.1 (13), VALID / IN_BETA_TESTING, usesNonExemptEncryption=false und vorgesehener interner Testerzugang bestätigt. Maschinenlesbar: build/testflight-build-13.json. Öffentlicher zugehöriger Quellcode: v1.0.1-build.13, Commit db6c932f3c8b47b6aca6eb846da8c2558d935507. Keine echte Bambu-Anmeldung oder Code-E-Mail wurde im Rahmen der Prüfung ausgelöst; der Nutzer prüft seinen empfangenen Code in der App. Die pausierte weitergehende Netzwerk-/Druckintegration wurde für diesen Fehlerfix nicht fortgesetzt.


## 8. Dezember 2026 – Filamentfarben und erreichbare Darstellung

Die Vorschau liest Bambu-Filamentfarben vor dem Geometrieaufbau, einschließlich
G-Code-Fußzeilen und `Metadata/project_settings.config`. Bemalte 3MF-Dreiecke
behalten eine explizite Filament-ID; gleiche Ausgangsfarben verschmelzen keine
Filamentplätze. Standard-3MF-Materialfarben bleiben unabhängig davon erhalten.
`Farben & Darstellung` ist dauerhaft direkt in der Ansicht erreichbar und öffnet
Drahtgitter (Modelle), STL-Modellfarbe, Schichten, Filament-Vorschaufarben mit
Zurücksetzen sowie Stützenanzeige und optionale orange Hervorhebung.
Die Vorschaufarbauswahl verändert keine Maschinenanweisungen/AMS-Zuordnung.

Prüfung: 20 Modelltests einschließlich echter Bambu-Dateien bestanden
(`Preview-Palette-Tests-v2.xcresult`). Zwei UI-Tests jeweils auf iPhone und iPad
bestanden (`Preview-Colours-UI-v2.xcresult`, `Preview-Colours-iPad.xcresult`).
Der Farbtest prüft tatsächlich gerenderte rote/blaue/orange Pixel, erreichbare
Filamentregler und die Entfernung orangefarbener Stützen nach dem Ausschalten.
Drahtgitter und Vollbild wurden zusätzlich aufgenommen und visuell kontrolliert.

Die getrennte Netzwerkentwicklung ist noch nicht Teil dieses App-Builds.
Der lokale Original-SDK-Versuch traf bei der Zertifikatsinitialisierung auf die
im Interpreter fehlende glibc-Warteoperation FUTEX_WAIT_BITSET. Die Ergänzung
für MATCH_ANY und absolute Echtzeit-/Monotoniefristen besteht den kontofreien
Gasttest einschließlich pthread_cond_timedwait (`runtime-futex-test.log`).
Das ist kein Nachweis einer abgeschlossenen Cloud-Dateiübertragung oder eines
Druckstarts; die vollständige Verbindung wird separat weiter geprüft.
