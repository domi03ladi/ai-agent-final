# Konzeption und Implementierung eines KI-Agenten zur intelligenten Abfrage heterogener Produktionsdaten

Dieses Repository enthält den Prototyp einer Bachelorarbeit zur Abstraktion komplexer Produktionsdatenlandschaften. Das System nutzt einen KI-Agenten, um natürliche Sprache in präzise Datenbankabfragen für heterogene Quellen (**TimescaleDB** & **Redis**) zu übersetzen.

## 📝 Über die Arbeit

Im modernen industriellen Umfeld (Industrie 4.0) liegen Daten oft in unterschiedlichen Systemen vor: Historische Zeitreihen in relationalen Datenbanken und Echtzeit-Statusdaten in In-Memory-Speichern.

Dieser Prototyp demonstriert eine **intelligente Abstraktionsschicht**, die:
- **Intent-Erkennung:** Nutzeranfragen analysiert und das Zielsystem identifiziert.
- **Automatisches Routing:** Abfragen dynamisch an TimescaleDB (SQL) oder Redis (Key-Value) leitet.
- **Synthese:** Komplexe Rohdaten in verständliche, natürliche Sprache transformiert.

## 🛠 Tech Stack

- **Backend:** Python, FastAPI, LangChain
- **KI-Modell:** OpenAI GPT-4o-mini
- **Datenbanken:** TimescaleDB (PostgreSQL), Redis
- **Frontend:** Angular

## 🚀 Getting Started

### Voraussetzungen
- Docker & Docker Compose installiert
- Eine `.env` Datei im Ordner `/backend` mit Ihrem `OPENAI_API_KEY`

### 1. Setup mit Daten-Generierung (Initialer Start)
Um das System inklusive des Datenbank-Seedings (Generierung von Test-Datensätzen) zu starten, nutzen Sie das `seed` Profil:

```shell
docker-compose --profile seed up --build
```

### 2. Standard-Start (ohne Neu-Generierung)
Wenn die Datenbanken bereits initialisiert wurden und Sie das System einfach nur starten möchten (schnellerer Start), lassen Sie das Profil weg:
```shell
docker-compose up
```

### 3. System stoppen und Daten löschen
Um alle Container zu stoppen und die Datenbank-Volumes (Inhalte) vollständig zu entfernen:
```shell
docker-compose --profile seed down -v
```

## Port-Belegung
Nach dem Start ist das System über folgende Ports erreichbar:

| Dienst | Port | Beschreibung |
| :--- | :--- | :--- |
| **Frontend** | `4200` | Die Web-Benutzeroberfläche (Chat-UI) |
| **Backend** | `8000` | FastAPI REST-API & Swagger Dokumentation (`/docs`) |
| **Redis Insights** | `8001` | GUI zur Visualisierung der Redis Echtzeitdaten |
| **Redis** | `6379` | Datenbank-Port für Redis |
| **PostgreSQL** | `5432` | Direkter Zugriff auf die TimescaleDB |

## Demo
Folgender Link führt zu einem Demo-Video des Agenten: https://www.youtube.com/watch?v=oIQfNi2c0HU

### Beispielfragen für den Agenten
- Welche 5 Fehlermeldungen traten in der letzten Woche am häufigsten auf?
- Zeige mir alle Alarme mit hoher Priorität, die an der workcell 'DEMA1020' aufgetreten sind.
- Gibt es Alarme, die zwar oft auftreten, aber immer nur sehr kurz sind?

- Wie viele Stunden war die Anlage DEMA1004 im letzten Monat im Status PRODUCTION?
- Wie verteilte sich der Status der Maschine gestern prozentual?
- Welche Workcell hatte in den letzten 7 Tagen die geringste Verfügbarkeit?

- Vergleiche die Zykluszeit von Werkzeug W-7053090603 mit Werkzeug W-7727180601
- Wie hoch war die durchschnittliche Zykluszeit für Artikel 705-309-004 gestern Morgen?
- Welcher Artikel produziert am meisten Ausschuss?

- Welcher Artikel wird gerade auf der FERR0090 produziert?
- Wie ist der Live-Status der Maschine DEMA1012?
- Welches Werkzeug hat aktuell die höchste Anzahl an produzierten Gutteilen?
