# STL Viewer für iPhone und iPad

Native SwiftUI-App zum Anzeigen von STL, OBJ/MTL einschließlich Bildtexturen in ZIP, Bambu-/MakerWorld-3MF und G-Code. Dateien lassen sich aus Dateien/„Öffnen in“ und über die Share Extension dauerhaft in die lokale Bibliothek übernehmen.

## Lokales Slicing

Der eingebettete originale Bambu-Studio-FFF-Kern erzeugt G-Code auf dem Gerät. Unabhängige iOS-Portierung, kein Produkt von Bambu Lab. Originalmodelle, Projektprofile, Objektbemalung und Modifikatoren bleiben im nativen 3MF-Import erhalten. Plattenauswahl, Fortschritt, Abbruch, Schichtvorschau, Stützenfilter und vollständiger G-Code-Export sind enthalten. Standardprofile für H2C, H2D, X1 Carbon und X2D sind offline gebündelt. Eine bereits geslicte 3MF benötigt für erneutes Slicing weiterhin Modellgeometrie.

Die direkte Druckeranbindung über ein Bambu-Konto ist noch nicht verfügbar. Kein physischer Drucktest wurde ausgeführt. STL Viewer sendet keine Druckaufträge. Obergrenzen und Architektur stehen in [Slicing/README.md](Slicing/README.md).

## Einstellungen und Bambu-Konto

„Modell slicen“ ist jetzt auch für STL und OBJ sichtbar. OBJ-ZIP wird aus derselben Geometrie wie die Vorschau geslicet; Farben/Texturen werden nicht automatisch Filamenten zugeordnet. Rohmodelle werden ohne Skalierung auf dem Druckbett zentriert und auf Z=0 gesetzt.

Die eigene Seite Einstellungen bietet den durchsuchbaren nativen FFF-Parameterkatalog mit deutschen Bambu-Texten. Eigene Abweichungen überschreiben beim Slicen das gewählte Profil und werden nativ validiert. Grundlegende Werte besitzen Schalter/Auswahlfelder, komplexe Listen und G-Code bleiben im ursprünglichen Bambu-Werteformat editierbar. Externe Nachbearbeitungsskripte bleiben auf iOS gesperrt.

Optional: direkte Bambu-Anmeldung per Passwort oder E-Mail-Code und Abruf gebundener Drucker. Konto/Region/Token werden gerätegebunden im iOS-Schlüsselbund gespeichert, Passwörter nicht dauerhaft. Der Entwickler betreibt keinen Proxy. Ohne eigenes Konto kann der Transport mit den enthaltenen Tests geprüft werden; eine Live-Nutzerkonto- oder Druckprüfung wird damit nicht behauptet. **Cloud-Druck ist bis zur akzeptierten mobilen Bambu-App-Identität weiterhin nicht verfügbar.** Auch CAD-/Bemalungswerkzeuge und weitere Desktop-Funktionen sind nicht automatisch Teil dieses mobilen Viewers. Die öffentliche Datenschutzerklärung beschreibt die optionale Übermittlung an Bambu.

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
