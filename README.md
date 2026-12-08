# STL Viewer für iPhone und iPad

Native SwiftUI-App zum Anzeigen von STL, OBJ/MTL einschließlich Bildtexturen in ZIP, Bambu-/MakerWorld-3MF und G-Code. Dateien lassen sich aus Dateien/„Öffnen in“ und über die Share Extension dauerhaft in die lokale Bibliothek übernehmen.

## Lokales Slicing

Der eingebettete originale Bambu-Studio-FFF-Kern erzeugt G-Code auf dem Gerät. Unabhängige iOS-Portierung, kein Produkt von Bambu Lab. Originalmodelle, Projektprofile, Objektbemalung und Modifikatoren bleiben im nativen 3MF-Import erhalten. Plattenauswahl, Fortschritt, Abbruch, Schichtvorschau, Stützenfilter und vollständiger G-Code-Export sind enthalten. Standardprofile für H2C, H2D, X1 Carbon und X2D sind offline gebündelt. Eine bereits geslicte 3MF benötigt für erneutes Slicing weiterhin Modellgeometrie.

Der direkte Druckstart über ein Bambu-Konto ist noch nicht verfügbar. Kein physischer Drucktest wurde ausgeführt. STL Viewer sendet keine Druckaufträge. Obergrenzen und Architektur stehen in [Slicing/README.md](Slicing/README.md).

## Einstellungen und Bambu-Konto

„Modell slicen“ unterstützt STL, OBJ, OBJ-ZIP und 3MF. Rohgeometrie wird ohne Skalierung auf dem Druckbett zentriert. Die Einstellungen bieten den durchsuchbaren nativen FFF-Parameterkatalog mit deutschen Bambu-Texten; eigene Abweichungen werden nativ validiert. Externe Nachbearbeitungsskripte bleiben auf iOS gesperrt.

Der lokale Slicer erzeugt G-Code, ein geslictes Bambu-3MF-Druckpaket ohne Quellgeometrie und eine getrennte Transportkonfiguration ohne ausführbaren G-Code. Die Bibliothek prüft übereinstimmende Bytes/Metadaten und speichert alles gemeinsam. Das Druckpaket lässt sich teilen und wieder öffnen. Materialfarben und H2-Düsenwerte kommen aus der effektiven Slicing-Konfiguration, nicht aus Dateinamen oder geschätzten Gerätewerten.

Optional: unmittelbare Bambu-Anmeldung per Passwort oder E-Mail-Code, Druckerliste sowie native TLS/MQTT-Verbindung zum ausgewählten Drucker für Status und AMS-Meldungen. Konto/Region/Token werden gerätegebunden im iOS-Schlüsselbund gespeichert, Passwörter nicht dauerhaft. Der Entwickler betreibt keinen Proxy. Teilmeldungen erneuern nicht stillschweigend die Gültigkeit alter AMS-/Düsenbestände. Die Tests verwenden kontrollierte Antworten; ein Live-Konto- oder Drucktest wird damit nicht behauptet.

**Der direkte Cloud-Druckstart ist weiterhin nicht implementiert.** Der vorhandene proprietäre macOS-Netzwerkbaustein wurde nicht als funktionierendes iOS-SDK eingebettet. Details zum tatsächlich ausgeführten, von der Modulinitialisierung zurückgewiesenen Adapterversuch und zu den separat funktionierenden nativen Komponenten: [Native Bambu-Anbindung](docs/native-bambu-network.md). Keine Integration über einen eigenen Server und keine Integrations-E-Mail.

Netzwerkverträge auf macOS ohne Bambu-Konto prüfen: `bash scripts/test-native-network.sh`. Paket-/Speicherprüfung mit dem echten iOS-Simulator-Code, auch ohne gebootete Oberfläche: `python3 scripts/test-native-print-package.py --device <eigene-Simulator-UUID>`. Die verwendeten Druck-/Materialdaten sind synthetische Fixtures. Der optionale Schalter `--druckwerk-worker <Pfad>` vergleicht Pakete mit dem dort vorhandenen lesenden Parser; er ist keine Laufzeitabhängigkeit der App.

## E-Mail-Code-Anmeldung

Ab Build 13 werden erfolgreiche Code-Versandbestätigungen ohne JSON-Inhalt richtig verarbeitet. „Vorhandenen Code eingeben“ öffnet die Code-Eingabe ohne erneute E-Mail-Anforderung. Die Tastatur kann über „Fertig“ geschlossen werden. Ablehnungen bleiben Fehler; eine leere Loginantwort erzeugt keine Sitzung. Eine Anmeldung wird erst nach gültigem Token, Druckerliste und Kontoidentität gespeichert.

Die Prüfung verwendet URLProtocol-Antworten und einen iPhone-UI-Test mit einer ungültigen Testadresse; sie verschickt keine echte E-Mail und löst keine Druckeraktion aus.

## Getrennter lokaler Netzwerkprototyp

Nicht im TestFlight-Build 11 enthalten: [RuntimePrototype](Networking/RuntimePrototype) führt das unveränderte originale Linux-Netzwerkmodul über einen JIT-freien Interpreter lokal aus. Im iOS-Simulator sind Modulinitialisierung, Agent-Erzeugung und Rückkehr zum eingebetteten Host geprüft. Kontoverbindung und Druckversand sind darüber noch nicht geprüft. Die erforderliche Isolation gegenüber dem App-Prozess und die Verteilung sind offen; das ist kein bereits eingebauter Cloud-Druckstart. Proprietäre Module und Kontodaten werden nicht mit diesem Quellversuch verteilt.

## Aus Quellcode bauen

Erforderlich: macOS, vollständiges Xcode mit iOS-/Simulator-SDK, Python 3, Git, Perl, Make und Ruby mit dem Gem `xcodeproj` (zum Erzeugen des Projekts). iOS 17 oder neuer, arm64. CMake 3.31.6 wird lokal in einer virtuellen Umgebung installiert. Gepinnte Abhängigkeiten werden aus öffentlichen Originalquellen geladen und mit SHA-256 geprüft.

Einen separaten sauberen BambuStudio-Checkout anlegen und exakt folgende Revision verwenden:

```sh
git clone https://github.com/bambulab/BambuStudio.git ../BambuStudio
git -C ../BambuStudio checkout 23a33758933e712c6041e1f8f135f7d6b50004aa
python3 Slicing/build-engine.py --sdk iphoneos --jobs 2
python3 Slicing/build-engine.py --sdk iphonesimulator --jobs 2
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
