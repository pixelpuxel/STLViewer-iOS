# Lokales 3MF-Slicing in STL Viewer

Stand 5. Dezember 2026: Der originale Bambu-Studio-FFF-Kern ist als statische arm64-Bibliothek für iOS und iOS Simulator gebaut und mit der SwiftUI-App verbunden. Slicing läuft ohne Server auf dem Gerät. Der geänderte Build ist erst nach vollständiger Simulator-/TestFlight-Prüfung als ausgeliefert zu melden.

## Bedienung und Daten

Eine STL, OBJ, ein OBJ-ZIP oder eine 3MF öffnen und „Modell slicen“ wählen. Druckplatte, Druckprofil und Druckfläche prüfen. Ein vorhandenes Bambu-Projektprofil wird standardmäßig übernommen. Für generische 3MF-Dateien stehen aufgelöste Herstellerprofile für H2C, H2D, X1 Carbon und X2D mit verschiedenen Düsen bereit; Drucker-/Materialwahl ist ausdrücklich erforderlich. Der native Import erhält die Modellvolumina, Bemalung, Modifikatoren, Schichthöhen und Einstellungen. Eine bereits geslicte 3MF kann erneut geslicet werden, wenn sie die Modellgeometrie enthält.

Fortschritt und Abbruch laufen über eine C-/Swift-Brücke, der Worker nutzt maximal zwei TBB-Threads. Der fertige G-Code wird als neue Datei dauerhaft in der Bibliothek gespeichert und unmittelbar angezeigt. Zwischen Originalmodell, eingebetteten Platten und lokalem Ergebnis kann gewechselt werden. Der Export verwendet die vollständigen G-Code-Bytes. Der Stützen-Schalter filtert ausschließlich die Vorschau.

Begrenzungen: Quelle maximal 256 MB; lokaler Slicing-Import maximal eine Million Dreiecke. Die vorhandene Vorschaugrenze für G-Code bleibt drei Millionen Segmente. Externe Nachbearbeitungsskripte werden mit ausdrücklicher Fehlermeldung abgewiesen. Das App-Formatangebot umfasst triangulierte FFF-Modelle; STEP-/SVG-CAD-Erzeugung und Resin-Hollowing sind keine angebotenen Funktionen. Bereits triangulierte Text-/Emboss-Volumina in 3MF bleiben erhalten. Boolesche Geometrie verwendet die im Bambu-Kern vorhandenen CGAL-/MCUT-Backends.

## Quellen und Lizenz

Der Nutzer hat AGPL-Quellcodebereitstellung und benötigte Abhängigkeiten ausdrücklich freigegeben. Bambu-Revision: `23a33758933e712c6041e1f8f135f7d6b50004aa`, als öffentlicher Commit im offiziellen Repository verifiziert. Der benachbarte BambuStudio-Checkout wird nicht verändert. `engine_source.py` prüft Revision und sauberen Zustand. Plattformanpassungen werden in einer isolierten Build-Kopie angewendet; Änderungen stehen in `prepare-engine.py`.

Quellcode: https://github.com/pixelpuxel/STLViewer-iOS . Herkunft der iPad-Plattformadapter und übernommene Lizenz: `THIRD_PARTY_NOTICES.md` und `LICENSE-AGPL-3.0.txt`. Die Herstellerprofile und Bibliotheksquellen werden mit gepinnten Versionen/SHA-256 geladen. Alle erforderlichen Lizenztexte und Copyright-Hinweise werden in die App eingebunden. Apple-Signierschlüssel, Zertifikate, private Kontakte und Nutzerdateien gehören nicht zur Quellcode-Veröffentlichung.

## Bauen

Ein sauberer Checkout der oben genannten Bambu-Revision muss neben dem App-Projekt liegen. Alternativ `STLVIEWER_BAMBU_SOURCE` setzen. Xcode mit iOS-/Simulator-SDK, Python 3, Git, Perl und Make sind erforderlich. CMake 3.31.6 wird bei Bedarf in einer isolierten virtuellen Umgebung unter build installiert.

```sh
python3 Slicing/build-engine.py --sdk iphoneos --jobs 2
python3 Slicing/build-engine.py --sdk iphonesimulator --jobs 2
ruby scripts/project.rb
```

Das Ergebnis liegt unter `Slicing/Artifacts/iphoneos` bzw. `Slicing/Artifacts/iphonesimulator`. Der App-Target bindet nur die passende statische Bibliothek ein; die Share Extension enthält den Slicer nicht. OpenSSL/CURL und das proprietäre Desktop-Netzwerkmodul werden nicht in den Slicing-Kern gepackt. MD5-Dateiprüfsummen verwenden die iOS-Systemimplementierung, Logging verwendet private OS-Logs, Desktop-Prozessausführung ist ausgeschlossen. Source- und Gerätearchitektur werden getrennt geprüft; macOS-arm64 ersetzt keine iOS-Bibliothek.

## Prüfung

`LocalSlicerTests` erzeugt mit dem echten Kern G-Code, prüft Stützpfade, Abbruch, alle vier Druckermodelle und unveränderte Originaldateien. Zusätzlich werden im privaten Workspace ein echtes Bambu-Projekt und eine bereits geslicte Bambu-Datei verarbeitet. Private Referenzdateien werden nur im Simulator bereitgestellt und weder eingebunden noch veröffentlicht. UI-Prüfung: `ViewerUITests/testRealOnDeviceSlicingAndSavedPreview`.

Kein physischer Drucktest wurde ausgeführt. Die direkte Bambu-Konto-Druckeranbindung ist noch nicht verfügbar: Der vorhandene offizielle Netzwerk-Binärbaustein ist für macOS; die Cloud-Integration benötigt eine akzeptierte Slicer-Identität/Signatur. Für die offizielle mobile Integration ist eine konkrete Anfrage an Bambu vorbereitet. Es werden keine proprietären Signierschlüssel übernommen. Quellen: https://github.com/bambulab/BambuStudio und https://blog.bambulab.com/updates-and-third-party-integration-with-bambu-connect/ .


## STL/OBJ, Einstellungen und Bambu-Konto (Erweiterung vom 5. Dezember)

STL und OBJ verwenden die bereits validierte Viewer-Geometrie. Der Swift-Adapter schreibt ausschließlich eine temporäre binäre STL als Eingabe für den Original-Bambu-Importer; Einheiten, Achsen, relative Teilepositionen und Dreiecke bleiben erhalten. Die Originaldatei einschließlich MTL/Bildtexturen bleibt unverändert. Der native Adapter zentriert diese Rohgeometrie auf dem gewählten Druckbett und setzt sie auf Z=0, ohne sie zu skalieren. Überschreitet sie den Bauraum, wird das Slicen mit einer Fehlermeldung abgebrochen. OBJ-Bildtexturen werden nicht automatisch in Filamentzuordnungen umgewandelt; Rohmodelle verwenden das gewählte Material.

Die eigene Seite Einstellungen ist über das Zahnrad zugänglich. Der Parameterkatalog wird direkt aus `print_config_def` des eingebetteten FFF-Kerns und dem effektiven Projekt-/Standardprofil erzeugt. Suche, Kategorien, deutsche Upstream-Texte, Auswahlwerte, Booleschalter, Zahlen, Listen und mehrzeiliger G-Code sind vorhanden. Eigene Abweichungen werden lokal gespeichert, beim Slicen angewendet und vom nativen Konfigurationsvalidator geprüft. Unveränderte Parameter stammen weiterhin aus dem gewählten Profil. Externe Nachbearbeitungsskripte bleiben auf iOS ausdrücklich nicht ausführbar. Das ist keine Behauptung vollständiger Desktop-Funktionsgleichheit: CAD-Bearbeitung, Bemalungswerkzeuge, AMS-Zuordnungsdialoge und physische Druckersteuerung sind dadurch nicht hinzugefügt.

Bambu-Konto: Eine eigenständige URLSession-Anbindung implementiert Passwort-/E-Mail-Code-Anmeldung und die gebundenen Drucker der gewählten Bambu-Region. Sitzungstoken/Konto/Region werden gerätegebunden im iOS-Schlüsselbund gespeichert, Passwörter nicht dauerhaft. Es gibt keinen Proxy über einen Entwickler-Server. Transporttests prüfen Anmeldung, Bestätigungsschritt, verweigerten Druckerabruf, abgelaufene Sitzung und Abmeldung. Ohne gespeicherte Bambu-Zugangsdaten wurde keine Live-Anmeldung in das Nutzerkonto behauptet. Direkter Cloud-Druck bleibt mangels akzeptierter mobiler App-Identität offen. Die UI kennzeichnet dies und sendet keine Testdrucke.

API-Provenienz: dokumentierte Originalbeobachtungen unter https://github.com/Doridian/OpenBambuAPI/blob/main/cloud-http.md ; vorhandene funktionierende Konto-/Druckerlese-Anbindung im Workspace als zusätzlicher Abgleich. Offizielle Integrationsvorgaben: https://blog.bambulab.com/updates-and-third-party-integration-with-bambu-connect/ . Keine proprietären Signierschlüssel oder Bambu-Desktop-Identitäten werden kopiert.
