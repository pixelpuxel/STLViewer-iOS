# STL Viewer für iPhone und iPad

Native SwiftUI-App zum Anzeigen von STL, OBJ/MTL einschließlich Bildtexturen in ZIP, Bambu-/MakerWorld-3MF und G-Code. Dateien lassen sich aus Dateien/„Öffnen in“ und über die Share Extension dauerhaft in die lokale Bibliothek übernehmen.

## Lokales Slicing

Der eingebettete originale Bambu-Studio-FFF-Kern erzeugt G-Code auf dem Gerät. Unabhängige iOS-Portierung, kein Produkt von Bambu Lab. Originalmodelle, Projektprofile, Objektbemalung und Modifikatoren bleiben im nativen 3MF-Import erhalten. Plattenauswahl, Fortschritt, Abbruch, Schichtvorschau, Stützenfilter und vollständiger G-Code-Export sind enthalten. Standardprofile für H2C, H2D, X1 Carbon und X2D sind offline gebündelt. Eine bereits geslicte 3MF benötigt für erneutes Slicing weiterhin Modellgeometrie.

Der direkte Bambu-Cloud-Versand ist ab Build 15 als Beta integriert. Ein physischer Druckstart wurde noch nicht bestätigt. Konto, Cloud-Broker, Zertifikatsinitialisierung und H2C-Bereitmeldung wurden auf der lokalen Original-SDK-Laufzeit live geprüft. Obergrenzen und Architektur stehen in [Slicing/README.md](Slicing/README.md).

## Ausgangsmodell erhalten und wiederfinden ab Build 21

Beim Aufbereiten importierter Druckplatten mit Geometrie bewahrt die App jetzt das vollständige Ausgangsprojekt samt Prüfsumme und Quellplattenindex zum Druckergebnis auf. Ein bekanntes Modell öffnet direkt im Slicer. Für ältere Druckergebnisse ohne Quellenverknüpfung wird auf Anfrage in der eigenen Bibliothek nach einem eindeutigen Projekt mit identischem G-Code-Hash, Maschinen- und Düsenprofil und tatsächlich ladbarer Modellgeometrie gesucht. Es gibt keine Dateinamenheuristik und keinen Download; die Suche ist auf 24 Archive und 512 MiB komprimierte Eingaben begrenzt. Verschiedene passende Archivfassungen werden nicht automatisch ausgewählt.

Fehlt die Zuordnung weiterhin, erscheint eine Erklärung. Die Dateiauswahl öffnet erst nach „Originalmodell auswählen“; Abbrechen erhält die aktuelle Druckdatei. Ein bloßer Druckpfad ist keine ursprüngliche Modellgeometrie. Synthetische Prüfungen decken Erhalt nach Neustart/Entfernen des ursprünglichen Testimports, eindeutige Wiederfindung, mehrdeutige Treffer und den UI-Weg ohne spontanen Dateidialog ab. Der direkte Slicerweg mit gespeicherter Quelle bleibt geprüft.

## Drucker wählen und erneut slicen ab Build 20

„Neu slicen · Drucker wählen“ ist auch beim Wiederöffnen von G-Code direkt erreichbar. Die App verwendet die aufbewahrte Quellgeometrie oder lässt das Originalmodell auswählen. Im Versanddialog ist Neuslicen unabhängig vom derzeitigen Profil verfügbar. Der Slicer bietet eine eigene Auswahl „Druckermodell“ für X1 Carbon, H2C, H2D und X2D; ein alter gebundener Drucker verhindert keinen Wechsel auf ein anderes Standardprofil.

Vor Startprüfung und GO kann die eigene Vorbereitung durch einen anderen Zieldrucker beendet werden. Während Startprüfung/Übertragung oder für aktive Aufträge anderer Fenster bleibt der Wechsel gesperrt. Die UI aktualisiert den Abschluss einer abgebrochenen Runtime auch nach dem Generationstokenwechsel. Alte ausführbare Dateien bleiben unverändert. Kontodrucker lassen sich über „Druckerliste aktualisieren“ erneut laden; ein physischer Druckstart wurde in diesen Offline-UI-Tests nicht ausgelöst.

## Große komprimierte Modelle ab Build 19

Die bisherige 768-MB-Grenze summierte unbenutzte Archiveinträge und bezeichnete außerdem einen einzelnen benötigten Eintrag über 256 MB fälschlich als Gesamtarchivüberschreitung. Die Verzeichnisprüfung lehnt ein Archiv aus diesem Grund nicht mehr pauschal ab. Benötigte 3MF-Modell-XML wird bis 2 GiB über eine geprüfte temporäre Datei in 64 KiB-Blöcken verarbeitet. Die Geometrie liegt anschließend in numerischen Punkt-/Indexarrays; Punkte und Dreiecke erzeugen keine einzelnen XML-Objekte. CRC-, Größen-, Speicherplatz- und gemeinsame Geometriegrenzen bleiben aktiv. Andere benötigte Archiveinträge bleiben auf 256 MiB beschränkt, Quelldateien auf 256 MiB, Vorschaugeometrie auf 3 Millionen Dreiecke.

Die öffentliche synthetische Fixture `Large-Streaming.3mf` ist 2,4 MB klein und enthält über 1 GiB entpackte Daten, davon 257 MiB aktive Modell-XML. Sie zeigt exakt eine farbige 20×15-mm-Fläche. Generator: `python 3 scripts/create-large-archive-fixture.py`; Simulatorseeding: `python 3 scripts/seed-large-archive-test.py <eigene-Simulator-UUID>`. Native und iPhone-/iPad-Tests prüfen Einlesen, Farbe/Abmessungen, erneutes Öffnen, Prüfsummen, Cleanup und die Speichergrenze über getrennte Objekte. Die konkrete 30-MB-Datei aus dem Nutzerbericht wurde nicht bereitgestellt und deshalb nicht als geprüft ausgegeben.

## Lokaler Modulstart ab Build 17

Der Ladefehler208 wird behoben, indem Gastprogramm und ELF-Loader auf Lesbarkeit statt native Darwin-Ausführbarkeit geprüft werden. Der JIT-freie Interpreter und das unveränderte Original-SDK bleiben lokal. Ein gezielter Test reproduziert208 mit gesperrtem X_OK und besteht nach der Korrektur24 Gastaufrufe sowie das Laden des Originalmoduls bis zum absichtlich leeren Anmeldungseingang. Der Abbruch dort endet ohne SDK-Destruktorrennen.25 Offline-Versandverträge und iPhone-/iPad-UI-Prüfungen bestehen; ein physischer Druckstart ist damit weiterhin nicht bestätigt.

## Druckerprofilwechsel ab Build 16

Der Versanddialog zeigt das tatsächliche Maschinen- und Düsenprofil der Datei und wählt nur einen Drucker desselben Modells voraus. Bei einem anderen Ziel führt „Für … neu slicen“ zur lokalen Neuberechnung mit dem passenden Profil und zurück zum Versanddialog. Neue lokale Slicing-Ergebnisse bewahren ein SHA-256-geprüftes Ausgangsmodell mit Quellplattenindex auf. Für ältere Ergebnisse kann das Original ausgewählt werden. Bestehende Maschinenanweisungen werden niemals nur umbenannt oder umetikettiert.

Der X2D-zu-X1C-Wechsel wurde mit echten lokalen Slicer-Ergebnissen und UI-Tests auf iPhone/iPad geprüft. Das UI verwendet dafür ein ausschließlich in Debug enthaltenes synthetisches Konto; kein Druckbefehl wird versendet. Der physische Cloud-Druckstart bleibt separat unbestätigt.

## Einstellungen und Bambu-Konto

„Modell slicen“ unterstützt STL, OBJ, OBJ-ZIP und 3MF. Rohgeometrie wird ohne Skalierung auf dem Druckbett zentriert. Die Einstellungen bieten den durchsuchbaren nativen FFF-Parameterkatalog mit deutschen Bambu-Texten; eigene Abweichungen werden nativ validiert. Externe Nachbearbeitungsskripte bleiben auf iOS gesperrt.

Der lokale Slicer erzeugt G-Code, ein geslictes Bambu-3MF-Druckpaket ohne Quellgeometrie und eine getrennte Transportkonfiguration ohne ausführbaren G-Code. Die Bibliothek prüft übereinstimmende Bytes/Metadaten und speichert alles gemeinsam. Das Druckpaket lässt sich teilen und wieder öffnen. Materialfarben und H2-Düsenwerte kommen aus der effektiven Slicing-Konfiguration, nicht aus Dateinamen oder geschätzten Gerätewerten.

Optional: unmittelbare Bambu-Anmeldung per Passwort oder E-Mail-Code, Druckerliste sowie native TLS/MQTT-Verbindung zum ausgewählten Drucker für Status und AMS-Meldungen. Konto/Region/Token werden gerätegebunden im iOS-Schlüsselbund gespeichert, Passwörter nicht dauerhaft. Der Entwickler betreibt keinen Proxy. Teilmeldungen erneuern nicht stillschweigend die Gültigkeit alter AMS-/Düsenbestände. Die Regressionstests verwenden kontrollierte Antworten; der separat dokumentierte Live-Test bestätigt Konto und Original-SDK-Bereitschaft am H2C. Ein Druckstart ist damit nicht bestätigt.

**Cloud-Versand in Build 15:** Nach lokalem Slicing oder beim Anzeigen einer geslicten 3MF-Druckplatte führt „An Drucker senden“ zur Druckerauswahl, aktuellen AMS-Belegung, Düsenprüfung und ausdrücklichen Druckbestätigung. Das unveränderte Linux-Originalmodul läuft über einen JIT-freien lokalen Interpreter im App-Prozess; Slicing und Aufbereitung bleiben auf dem Gerät. Die erste Verbindung dauert mehrere Minuten. Die tatsächliche Dateiübertragung und der physische Jobstart bleiben bis zum konkreten Hardwaretest unbestätigt. Kein eigener Laufzeitserver und keine Integrations-E-Mail. Details und reproduzierbare Kompatibilitätsprüfungen: [Original-SDK-Laufzeit](Networking/RuntimePrototype/README.md).

Netzwerkverträge auf macOS ohne Bambu-Konto prüfen: `bash scripts/test-native-network.sh`. Paket-/Speicherprüfung mit dem echten iOS-Simulator-Code, auch ohne gebootete Oberfläche: `python3 scripts/test-native-print-package.py --device <eigene-Simulator-UUID>`. Die verwendeten Druck-/Materialdaten sind synthetische Fixtures. Der optionale Schalter `--druckwerk-worker <Pfad>` vergleicht Pakete mit dem dort vorhandenen lesenden Parser; er ist keine Laufzeitabhängigkeit der App.

## E-Mail-Code-Anmeldung

Ab Build 13 werden erfolgreiche Code-Versandbestätigungen ohne JSON-Inhalt richtig verarbeitet. „Vorhandenen Code eingeben“ öffnet die Code-Eingabe ohne erneute E-Mail-Anforderung. Die Tastatur kann über „Fertig“ geschlossen werden. Ablehnungen bleiben Fehler; eine leere Loginantwort erzeugt keine Sitzung. Eine Anmeldung wird erst nach gültigem Token, Druckerliste und Kontoidentität gespeichert.

Die Prüfung verwendet URLProtocol-Antworten und einen iPhone-UI-Test mit einer ungültigen Testadresse; sie verschickt keine echte E-Mail und löst keine Druckeraktion aus.

## Lokale Netzwerklaufzeit

[RuntimePrototype](Networking/RuntimePrototype) enthält die Quellen und Bauadapter der jetzt integrierten lokalen Laufzeit. 24 Offline-Versandverträge sowie wiederholte Gast-/Host-Isolationstests sind bestanden. Die neue H2C-Kontoverbindung liefert aktuelle AMS- und Wechseldüsenbestände und erreicht Original-SDK-Bereitschaft. Das ist kein Nachweis eines physischen Druckstarts. Originalmodul, Kontodaten und private Zertifikatscaches sind nicht Bestandteil dieses öffentlichen Repositorys. Für einen vollständigen Neubau wird eine rechtmäßig bezogene Original-SDK-Kopie benötigt; die Runtime-Anleitung beschreibt ihre prüfsummengebundene Übernahme. GNU-/ISC-/MIT-Quellen und Lizenzhinweise sind referenziert bzw. enthalten.

## Aus Quellcode bauen

Erforderlich: macOS, vollständiges Xcode mit iOS-/Simulator-SDK, Python 3, Git, Perl, Make und Ruby mit dem Gem `xcodeproj` (zum Erzeugen des Projekts). iOS 17 oder neuer, arm64. CMake 3.31.6 wird lokal in einer virtuellen Umgebung installiert. Gepinnte Abhängigkeiten werden aus öffentlichen Originalquellen geladen und mit SHA-256 geprüft.

Einen separaten sauberen BambuStudio-Checkout anlegen und exakt folgende Revision verwenden:

```sh
git clone https://github.com/bambulab/BambuStudio.git ../BambuStudio
git -C ../BambuStudio checkout 23a33758933e712c6041e1f8f135f7d6b50004aa
python3 Slicing/build-engine.py --sdk iphoneos --jobs 2
python3 Slicing/build-engine.py --sdk iphonesimulator --jobs 2
# Danach Netzwerklaufzeit und Payload gemäß Networking/RuntimePrototype/README.md bauen.
ruby scripts/project.rb
open STLViewer.xcodeproj
```

Alternativ zeigt `STLVIEWER_BAMBU_SOURCE` auf diesen sauberen gepinnten Checkout. Der Upstream-Checkout wird nicht verändert. Native Quellen werden in eine isolierte Build-Kopie extrahiert und durch das veröffentlichte `prepare-engine.py` angepasst. Statische Bibliotheken entstehen separat pro SDK unter `Slicing/Artifacts` und werden nicht als Binärartefakte im Repository gespeichert. Der Erstbau benötigt Zeit und mehrere GB Speicher.

Für einen Gerätebuild ein eigenes Apple-Team auswählen (`STLVIEWER_TEAM_ID` beim Projektgenerator oder in Xcode), eigene Bundle-IDs und App-Group-ID in beiden Entitlements und `SharedImport.swift` eintragen. Dazu passende App-Group-Berechtigungen für App und Share Extension aktivieren. Private Signierung und TestFlight-Zugangsdaten sind nicht Bestandteil dieses öffentlichen Quellcodes. Der Simulator kann ad hoc ohne Apple-Team gebaut werden.

## Prüfung

`LocalSlicerTests` verarbeitet synthetische geschlossene 3MF-Modelle mit dem echten Slicer, prüft alle vier Druckermodelle, erzeugte Stützpfade, Mehrplatten-Koordinaten und Abbruch. `ViewerStoreTests` prüft Speicherung und Ansichtswechsel. Die UI-Prüfung `ViewerUITests/testRealOnDeviceSlicingAndSavedPreview` prüft den vollständigen Ablauf samt Neustart. Vor den Slicing-UI-Tests die synthetische Stützen-Datei sowie `STL-Slicing-Test.stl` und `OBJ-Slicing-Test.obj` aus `STLViewerTests/SlicingFixtures` in `Documents/Modelle/Local-Slicing-QA` des Simulator-App-Containers kopieren. Die System-Teilen-Tests benötigen ihre separat dokumentierten Testdateien. Der optionale private Bambu-Test wird ohne manuell bereitgestellte Referenzen übersprungen; private Dateien sind nicht enthalten.

```sh
xcodebuild -project STLViewer.xcodeproj -scheme STLViewer -destination 'platform=iOS Simulator,name=iPhone 17 Pro' CODE_SIGN_IDENTITY=- -only-testing:STLViewerTests test
```

## Lizenz und Kontakt

STL Viewer wird mit dem Slicing-Kern unter GNU AGPL Version 3 bereitgestellt: [LICENSE](LICENSE). Plattformadapter beruhen teilweise auf SvenCarstensen/BambuStudio-for-iPad, siehe [Herkunft](Slicing/THIRD_PARTY_NOTICES.md). Alle Drittanbieter behalten ihre Lizenzen und Urheberrechte; vollständige Texte und Hinweise unter `STLViewer/SlicingLicenses` sowie in den gepinnten Originalquellen. Die veröffentlichten Bau- und Plattformskripte gehören zum entsprechenden Quellcode.

Öffentlicher Kontakt: stlviewer@post.schreiber.info


Stand v1.0.1-build.14: Direkt erreichbare Darstellungsoptionen, editierbare
Filament-Vorschaufarben, korrekt gelesene Bambu-Fußzeilen-/Projektpaletten sowie
orange hervorhebbare und ausblendbare Stützen. 20 Modelltests sowie Farb-,
Stützen-, Drahtgitter- und Vollbildprüfungen auf iPhone/iPad bestanden.
Der eigenständige Netzwerk-Prototyp ist weiterhin nicht in diesem Build enthalten.


Stand des Quellcodes 1.0.1 (15): persistente ausgewählte Druckplatte, gemeinsame
Prüfsummenbindung für Paket/G-Code/Konfiguration, UUID-Abbruch und lokaler
Versandbeleg. Bei unklarer oder noch nicht bestätigter Übergabe wird ein weiterer
Versuch erst nach Prüfung des Druckers freigegeben. Verschiedene iPad-Fenster sind
an ihre jeweilige Datei gebunden. 14 Slicer-/Regeltests, zwei gezielte Transport- und
Speicherprüfungen sowie Import-/Darstellungs-UI-Tests auf iPhone/iPad bestanden.
Die tatsächliche TestFlight-Verfügbarkeit wird getrennt nach Apples Verarbeitung
geprüft. Ein physischer Druckstart wurde noch nicht ausgeführt.
