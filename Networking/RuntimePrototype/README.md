# Lokale Original-Bambu-Netzwerklaufzeit

Stand des Quellcodes zu 1.0.1 (15), 8. Dezember 2026. Das unveränderte originale Linux-Netzwerkmodul 02.08.02.54 läuft im iPhone-/iPad-Prozess über einen JIT-freien x86-64-Interpreter. Slicing, Paketaufbereitung, Filamentregeln und Netzwerkausführung bleiben auf dem Gerät. Bambu-Konto und Druckauftrag kommunizieren unmittelbar mit Bambu. Docker dient ausschließlich dem Bauen der Linux-Dateien auf dem Entwicklerrechner.

## Geprüfter Stand

- Saubere iPhoneOS- und iOS-Simulator-Bauten mit allen veröffentlichten Anpassungen.
- Originalmodul geladen, Originalagent erzeugt, Kontoidentität geprüft, Cloud-Broker verbunden, Zertifikatsinitialisierung und H2C-Bereitmeldung über den eingebetteten C-Einstieg erfolgreich (`DW_READY`, Rückgabe 0).
- Der produktive native MQTT-Client erhält dabei aktuelle AMS- und Wechseldüsenbestände. Ein Drucker mit `FAILED` und Fehler wird gesperrt.
- 24 Offline-Vertragsfälle für GO5, Druckoptionen, Platten, Düsenabfrage, UUID-gebundenen Abbruch und fehlerhafte Eingaben bestanden. Fake-Modul und synthetische Dateien lösen keine Netzwerk-/Druckeraktion aus.
- Wiederholte kontofreie Gastläufe prüfen Futex-Fristen, Signalrahmen, sekundäres `exit_group`, virtuelle Threadsignale, epoll (Level/Edge/One-shot) sowie VFS-gebundenes statfs. Host-Arbeitsverzeichnis, Deskriptoren und Deskriptoranzahl bleiben erhalten.
- iPhone-/iPad-UI: erzeugte und importierte geslicte 3MF öffnen den Versanddialog; Paket/G-Code/Konfiguration und Plattennummer bleiben nach erneutem Öffnen erhalten. Farben und Stützen sind tatsächlich gerendert geprüft.

**Ein physischer Datei-Upload und Druckstart sind noch nicht bestätigt.** Dafür müssen konkrete Datei, Drucker und freie Druckplatte gewählt werden. SDK-Bereitschaft ist kein Beleg eines gestarteten Drucks. Geräteausführung auf physischem iPhone/iPad und Apple Pencil bleiben vom Simulatornachweis getrennt.

## Quellen und Grenzen

- [Blink](https://github.com/jart/blink), ISC, Revision `49d7b85cd76b880c3a249c09f2c29977be5bc58c`.
- [epoll-shim](https://github.com/jiixyj/epoll-shim), MIT, Revision `18159584bb3d17e601b9315a7398ace018251bdc`. Statisch eingebunden, ohne globale Systemfunktions-Interposition.
- Ubuntu-Linux-Laufzeit: glibc/libc6 `2.39-0ubuntu8.9`, libgcc-s1/libstdc++6 `14.2.0-4ubuntu2~24.04.1`. Lizenztexte stehen in `STLViewer/SlicingLicenses`. Zugehörige Paketquellen: [glibc](https://launchpad.net/ubuntu/+source/glibc/2.39-0ubuntu8.9), [GCC 14](https://launchpad.net/ubuntu/+source/gcc-14/14.2.0-4ubuntu2~24.04.1).
- Das originale Bambu-Netzwerkmodul ist proprietär. Bambu Studio bezeichnet den optionalen Netzwerkbaustein selbst als nicht frei. Dieser Quellordner verteilt weder den Baustein noch seine privaten Schlüssel oder Kontodaten. Die AGPL-Freigabe des App-/Slicer-Quellcodes ist keine Aussage über Lizenzrechte am Originalmodul.
- SHA-256 des unveränderten Moduls: `bba49709c8dea14ba70251b43965646c0a5e2cde8fd133c64f764d425691bdf2`. Öffentliche Hersteller-CA aus dem gepinnten Bambu-Studio-Quellcode: `f504dc1c37bc9741b7a95198914e67f3f6f1d917b1e45eaa14b9e84eb7b51ec8`.

Es gibt keinen Download ausführbarer Module nach der Installation, keinen JIT und keinen Prozess-Fork. Das Gastdateisystem enthält nur die mitgelieferten Ressourcen und privaten App-Arbeitsdateien. Es wird kein Host-Wurzelverzeichnis eingeblendet. Gastdateinummern werden über VFS auf erworbene Hostreferenzen abgebildet; Gast-Stop-/Kill-Signale erreichen keinen fremden Hostprozess. Bei nicht beendbaren Gastthreads wird die Laufzeit gesperrt, statt den App-Prozess zu beenden.

Die Kompatibilität umfasst die tatsächlich benötigten und geprüften Linux-Aufrufe; sie ist keine vollständige Linux-Implementierung. Die erste Originalmodul-Verbindung dauert im Interpreter mehrere Minuten. Neue Original-SDK-Versionen benötigen erneute ABI-, Laufzeit- und Versandprüfung.

## Reproduktion

Voraussetzungen: vollständiges Xcode, Python 3, Git, GNU Make ≥4, CMake aus `build/slicer-tools` wie im Slicing-Bau, Docker als Buildwerkzeug und eine rechtmäßig bezogene unveränderte Original-SDK-ZIP der genannten Version. Keine bestehende Kontokonfiguration in Build-Verzeichnisse kopieren.

```sh
# Einmalige reine Build-Umgebung; kein laufender Dienst:
docker build -f Networking/RuntimePrototype/LinuxBuild.Dockerfile \
  -t stlviewer-linux-runtime:ubuntu24 Networking
python3 Networking/RuntimePrototype/build-linux-payload.py \
  --sdk-zip /Pfad/zum/originalen-linux-sdk.zip \
  --certificate /Pfad/zu/BambuStudio/resources/cert/slicer_base64.cer \
  --guest-root build/clean-linux-root

# Je SDK eine neue gepinnte, isolierte Interpreter-Baukopie:
python3 Networking/RuntimePrototype/build-probe.py \
  --blink-source /Pfad/zum/blink-checkout --make /Pfad/zu/gmake \
  --sdk iphonesimulator --isolated-vfs
python3 Networking/RuntimePrototype/build-core.py \
  --built-source /ausgegebener/iphonesimulator-baupfad --sdk iphonesimulator
# Dieselben zwei Schritte für --sdk iphoneos wiederholen.
```

`build-probe.py` übernimmt den exakt gepinnten Blink-Stand, schaltet JIT/Fork ab und wendet Futex-, DNS-, Einbettungs-, Signal-, Thread-, epoll- und Speicheradapter in definierter Reihenfolge an. epoll-shim wird aus der genannten unveränderten Revision gebaut. Linux-Abhängigkeiten und deren tatsächlich verwendete Paketversionen werden beim Payload-Bau erfasst. Der getestete Release-Lock steht in `Networking/runtime-lock.json`. Neuere Ubuntu-Pakete sind ein neuer Laufzeitstand und müssen erneut geprüft werden.

Für netzwerkfähige Simulatorprüfungen einen eigenen gebooteten Simulator und normales `simctl spawn` verwenden. `--standalone` besitzt in dieser Umgebung keinen funktionierenden Mach-Bootstrap für den nativen Namensauflöser. `RuntimeInputHarness.c` reicht nur Pfade auf argv weiter; Kontoanmeldung kommt ausschließlich über einen privaten Eingabekanal. Das separate `ReadOnlyAccountHarness.swift` akzeptiert ausschließlich `--check`, liest nur gebundene Drucker und kann keinen GO-Auftrag senden.

## Aufträge und Datenschutz

Der App-Manager bindet Originalbytes/Prüfsummen, Platte, Maschinenmodell, Druckfläche, Düsen und aktuelle AMS-Zuordnung an die Auswahl. H2C/Vortek erhält vor GO eine zur aktuellen Sitzung gehörende Düsenantwort. Profil-/Farbabweichungen brauchen eine ausdrückliche Auswahl; Vorschaufarben verändern keinen G-Code. Verschiedene iPad-Fenster können nicht über den Versanddialog einer anderen Datei deren Auftrag starten.

Ein lokaler Beleg wird vor GO geschrieben. Nach möglichem Versand gibt es keine automatische Wiederholung mit neuer Identität. SDK-Erfolg bedeutet Übergabe; erst eine frische Meldung mit dem genauen Auftragsnamen gilt als Druckerbestätigung. Unklare oder noch nicht bestätigte Übergaben müssen vor einem weiteren Vorbereiten vom Nutzer geprüft werden.

Anmeldung und Herstellerantworten werden weder als URL/Argument/Umgebungsvariable noch als Quellartefakt gespeichert. Der App-Schlüsselbund schützt die Sitzung. Moduldateien und Belege liegen geschützt und ohne Backup im privaten App-Bereich. Ein Build-Manifest erlaubt ausschließlich die vorgesehenen Binär-/CA-/NSS-Ressourcen; keine Kontokonfiguration, Protokolle oder Zertifikatscaches aus Tests gelangen ins Paket.

## Lesbare Gastdateien auf einem Host ohne Ausführungsfreigabe

Ab Build17 prüft der C-Einstieg Gastprogramm und ELF-Loader über VfsAccess(R_OK). Ein faccessat(X_OK) des Darwin-Hosts ist keine Voraussetzung für die JIT-freie Interpretation der Gastdateien und kann auf einem echten iPhone trotz lesbarer700-Dateien scheitern. Die vorhandenen ELF-, Modus- und VFS-Prüfungen im Loader bleiben bestehen. Der Interpreter erzeugt weiterhin keine nativ ausführbaren Speicherseiten.

RuntimeNoExecHarness.c überschreibt ausschließlich im separaten QA-Programm faccessat: X_OK liefert EACCES; alle anderen Prüfungen delegieren unverändert an Darwin. Mit den sechs kontofreien Probeprogrammen aus RuntimeBoundaryHarness.c muss die Produktionsbibliothek24 Aufrufe ohne FD-/CWD-Lecks abschließen. Die alte X_OK-Vorprüfung liefert stattdessen sofort208. Mit dem zusätzlichen Argument --sdk-load lädt derselbe Test das Originalmodul aus einem frischen, kontofreien Payload-Root mit qa-config/ und tmp/. Der Authentifizierungseingang bleibt /dev/null; erwartet werden die Ladephasen1–4 und Rückgabe6 am leeren Login, kein DW_READY oder GO. Dieser Test darf keine privaten Kontokonfigurationen verwenden.

Die UI-Profilwechselprüfung benötigt vor jedem Lauf ein frisches X2D-Ergebnis über scripts/seed-profile-recovery-test.py <eigene-Simulator-UUID>, da sie selbst ein neues X1C-Ergebnis mit demselben sichtbaren Dateinamen erzeugt.

Bei EOF am Login-Gate verwendet die eigene Bridge std::_Exit(6), da das Originalmodul zu diesem Zeitpunkt bereits Hintergrundthreads besitzt. Ein normales C++-return führte im gezielten Abbruchtest zu einem Destruktorabbruch91. Dieser Pfad erreicht keine Kontoanmeldung oder Dateiübertragung. Das Originalmodul selbst wird dafür nicht verändert.
