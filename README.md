# TV-Zeitschrift

iOS-App (SwiftUI, iOS 17+) – modernes TV-Programm nach Vorbild der KLACK-App, dunkles Glas-Design mit Pink-Violett-Akzent.

## Funktionen

- **Programm** – alle eigenen Sender untereinander, je Sender eine wischbare Zeile (jetzt → danach → …); wischt man eine Zeile, laufen alle anderen zeitlich mit
- **Zeitwahl** – Jetzt, 20:15, 22:00, Nacht oder beliebiger Tag + Uhrzeit (Tippen auf den Titel oben)
- **TV-Knopf** – einzelnen Sender mit ganzem Tagesprogramm anzeigen, Live-Link ins Netz
- **Übersicht** – Zeitleiste aller Sender (Sender untereinander, Zeit nach rechts) mit Jetzt-Linie
- **Suche** – auch Abkürzungen (z. B. „GZSZ“), voller Vorschautext, Glocke „Jede Folge“ für Mitteilungen vor jeder Folge
- **Folgen-Vorschau** – was in den nächsten Folgen passiert (Inhalte von fernsehserien.de, meist 3–4 Wochen im Voraus)
- **Widget** „Heute 20:15“ (klein, mittel, groß) – ab 23 Uhr das Programm von morgen
- **Streaming** – Live-TV im Netz (ARD, ZDF, arte, RTL+, Joyn …), Mediatheken, Streaming-Dienste
- **Genre** – Spielfilm, Serie, Doku, Sport, Nachrichten, Kinder, Show, Magazin
- **Details** – großes Bild, Beschreibung, Darsteller, Merken, Erinnerung (5 Min. vorher), Mediathek-Suche, Teilen, weitere Termine
- **Suche**, **Senderliste** (hinzufügen, sortieren, entfernen), **Menü** mit Programmquelle und Tagen im Voraus

## Programmdaten

Die App liest das offene XMLTV-Format (.xml oder .xml.gz). Voreingestellt sind freie, inoffizielle Quellen für Deutschland; eigene Adresse im Menü möglich. Nur für den privaten Gebrauch.
Aktualisierung automatisch alle 6 Stunden bzw. per Herunterziehen.

## Build

Codemagic baut bei jedem Push auf `main` eine unsignierte IPA → GitHub-Release → mit ArcticSign signieren.
Fester Link: `https://github.com/pahez331/TV-Zeitschrift/releases/latest/download/TV-Zeitschrift.ipa`
