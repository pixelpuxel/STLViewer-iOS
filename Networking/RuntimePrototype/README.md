# Lokaler Original-SDK-Prototyp (noch nicht in der App)

Dieser getrennte Versuch führt das unveränderte originale Linux-Netzwerkmodul innerhalb eines JIT-freien x86-64-Interpreters auf dem Gerät aus. Es gibt keinen Server zur Laufzeit. Proprietäre Module, Linux-Laufzeitdateien und Zugangsdaten sind nicht Bestandteil dieses Quellordners.

## Tatsächlich geprüft, 8. Dezember 2026

- Blink-Revision `49d7b85cd76b880c3a249c09f2c29977be5bc58c`, ISC-Lizenz: https://github.com/jart/blink.
- Geprüfte Originalressource: Linux-Netzwerkmodul 02.08.02.54. JIT und Prozess-Fork bei der Konfiguration abgeschaltet. Reine Interpretation mit virtueller 4-KiB-Gastadressierung.
- Interpreterkern für arm64-iOS-Simulator und arm64-iPhoneOS kompiliert. Geräteausführung ist damit nicht bewiesen.
- Originale Linux-Bibliothek im iOS-Simulator geladen und `bambu_network_create_agent` erfolgreich aufgerufen. `AgentProbe.cpp` verwendet kein Konto und ruft weder Netzwerkstart noch Anmelde- oder Druckfunktionen auf.
- Ein erster Aufruf als Bibliothek kehrte zweimal nach einem Linux-Testprogramm zum Host zurück. Nach Agent-Erzeugung scheiterte dieser erste Lauf an der internen SIGSYS-Threadunterbrechung. Der getrennte Folgeversuch mit gezielter Wake-Signalbehandlung und virtueller Gastsigaction-Tabelle erzeugte anschließend ebenfalls den Originalagenten und kehrte erfolgreich zum Host zurück (`HOST_RETURNED_AFTER_AGENT=0`). Vollständige App-Isolation bleibt separat zu prüfen. Der frische optimierte Reproduktionsbau bestand denselben vollständigen Ablauf in 114,5 Sekunden. Auch der saubere iPhoneOS-Neubau bestand; auf einem physischen Gerät wurde nichts ausgeführt.

Die vorherigen glibc-Heapfehler wurden im Emulator behoben: Bei abgeschalteter linearer Abbildung müssen `brk` und die ELF-Hilfswerte die virtuelle Gastseitengröße verwenden, nicht die größere Apple-Hostseitengröße. Die Bibliothek selbst wurde nicht gepatcht. Für iOS verwendet die Interpreter-Zufallsquelle `arc4random_buf`; nicht verfügbare Systemzeitänderung bleibt abgeschaltet.

## Reproduktion

`AgentProbe.cpp` mit einem Linux-x86-64-C++-Compiler und `-ldl` bauen. Ein privates Gastwurzelverzeichnis benötigt den zugehörigen ELF-Loader, glibc, libstdc++, libgcc sowie das unveränderte Originalmodul unter `/probe/libbambu_networking.so`, den Agent-Probe unter `/probe/linux-agent-probe` und ein leeres `/probe/config`. Das separate Linux-Hello-World muss `/probe/linux-hello` sein. Keine bestehende Kontositzung in diese Umgebung kopieren.

`build-probe.py` übernimmt einen sauberen, exakt gepinnten Blink-Checkout in eine neue isolierte Build-Kopie, konfiguriert ohne JIT/Fork, wendet nur die dokumentierten Plattformkorrekturen an und baut den EmbeddedProbe für den gewünschten SDK. Es installiert nichts auf dem Host und lädt kein proprietäres Modul herunter. GNU Make >= 4 ist ein Build-Werkzeug; kein Laufzeitdienst.

```sh
python3 Networking/RuntimePrototype/build-probe.py \
  --blink-source /Pfad/zum/gepinnten/blink \
  --make /Pfad/zu/gmake --sdk iphonesimulator
# Danach nur in einem eigenen Simulator:
xcrun simctl spawn --standalone SIMULATOR_UUID /Pfad/zum/EmbeddedProbe \
  /Pfad/zum/privaten/Gastwurzelverzeichnis /probe/linux-hello /probe/linux-agent-probe
```

## Noch erforderlich vor App-Einbau

Der Standalone-Proof ist kein vollständiger eingebetteter Drucktransport. Prozessweite Hostoperationen des Emulators (Signale, Timer, Verzeichnis, Ressourcenlimits, Exec/Exit) müssen isoliert oder gesperrt werden; die Threadbeendigung darf insbesondere keinen SIGKILL gegen den App-Prozess auslösen. Private Kanäle brauchen eigene Deskriptoren statt der App-Standardein-/ausgabe. Unbekannte SDK-Ausgaben dürfen weder Sitzungstoken noch signierte URLs protokollieren.

Die gezeigte Agent-Erzeugung prüft die stabile `std::string`-Agent-ABI; sie beweist keine passende `PrintParams`-Struktur für einen Druckstart. SDK-Version und exakt dazugehöriger Header müssen vor Übernahme der DruckWerk-Bridge gemeinsam fixiert werden. Insbesondere wird Cloud-Versand für X2D dadurch nicht als geprüft behauptet.

Danach folgen der tatsächlich eingebettete App-Test, Sitzung mit zutreffender STL-Viewer-Identität, Zertifikatsinitialisierung, unveränderlich gebundene Datei-/Drucker-/Düsen-/AMS-Daten, Übertragung und dauerhaft unterscheidbarer Startstatus. DruckWerks Bridge verwendet an einigen Stellen Desktop-Identitätsheader; diese werden nicht ungeprüft als STL-Viewer-Identität übernommen. Ein Originalmodul darf nicht allein aufgrund der AGPL-Freigabe des Slicers als frei redistribuierbar behandelt werden. Hersteller- und Apple-Verteilungsvorgaben bleiben für eine Auslieferung gesondert zu prüfen. Keine Integrations-E-Mail und kein eigener Server werden hierdurch angelegt.
