# Vagoo - Il tuo viaggio, semplificato

[![iOS 26+](https://img.shields.io/badge/iOS-26.0%2B-blue.svg?style=flat)](https://developer.apple.com/ios/)
[![Swift 6.2](https://img.shields.io/badge/Swift-6.2-orange.svg?style=flat)](https://developer.apple.com/swift/)
[![SwiftUI](https://img.shields.io/badge/UI-SwiftUI-3F88F9.svg?style=flat&logo=swift&logoColor=white)](https://developer.apple.com/swiftui/)
[![License: GPL v3](https://img.shields.io/badge/License-GPLv3-blue.svg)](https://www.gnu.org/licenses/gpl-3.0)

**Vagoo** è l'applicazione definitiva per il pendolare moderno. Sviluppata interamente in **SwiftUI**, Vagoo elimina la complessità del viaggio unendo il monitoraggio dei treni in tempo reale con una gestione avanzata dei titoli di viaggio e dei posti a sedere, il tutto in un design nativo ed essenziale.

## 📱 Screenshots

<p float="center">
  <img src="Images/Screenshots/iPhone%20Pro/1.png" width="268" />
  <img src="Images/Screenshots/iPhone%20Pro/2.png" width="268" />
  <img src="Images/Screenshots/iPhone%20Pro/3.png" width="268" />
  <img src="Images/Screenshots/iPhone%20Pro/4.png" width="268" />
  <img src="Images/Screenshots/iPhone%20Pro/5.png" width="268" />
  <img src="Images/Screenshots/iPhone%20Pro/6.png" width="268" />
  <img src="Images/Screenshots/iPhone%20Pro/7.png" width="268" />
</p>

<p float="center">
  <img src="Images/Screenshots/iPhone%20Duo/Open/1.png" width="410" />
  <img src="Images/Screenshots/iPhone%20Duo/Open/2.png" width="410" />
</p>

## ✨ Ultimo aggiornamento

Rail ora si chiama **Vagoo**. I viaggi, i biglietti e gli abbonamenti già salvati restano al loro posto.

* **Mappa** — il treno si muove lungo i binari veri, con velocità, orari, ritardi e binario di ogni fermata
* **Assistente** — chiedi il viaggio migliore o più economico, sui dispositivi con Apple Intelligence
* **Inviti** — fai seguire il tuo treno a un'altra persona, con la sua email o il suo numero iCloud
* **Biglietti** — apri il sito per comprarli e Vagoo aggiunge carrozza, posto e codice
* **Ricerca** — tratte e numeri recenti, stazioni vicine e filtro per l'alta velocità
* **Live Activity e notifiche** — ridisegnate e più leggibili
* **Introduzione** — poche pagine animate al primo avvio, e una nuova icona

## ✨ Funzionalità

* **Gestione Abbonamenti (Pass):** Sistema integrato per digitalizzare abbonamenti settimanali, mensili o annuali, con importazione automatica dalla propria casella email.
* **Ricerca Intelligente per Tratta:** Ricerca stazione-stazione con fermata intermedia opzionale o ritorno, soluzioni multiple, prezzo comparato a colpo d'occhio, filtri per durata/costo/cambi e gestione di coincidenze e bus sostitutivi.
* **Assistente (Apple Intelligence):** Chat in "Oggi", sui dispositivi che la supportano: trova i viaggi migliori e più economici, andata e ritorno, propone date vicine che costano meno e risponde su treni, stazioni e posti.
* **Tabellone Stazione Live:** Consultazione di partenze e arrivi in tempo reale per qualsiasi stazione, con possibilità di salvare un treno trovato direttamente nei propri viaggi.
* **Notifiche di Viaggio:** Promemoria locali configurabili prima di partenza, arrivo o scadenza di un abbonamento, con apertura diretta del viaggio al tocco della notifica.
* **Statistiche di Viaggio:** Riepilogo personale nel profilo con treni presi, distanza percorsa, ritardi e cancellazioni, calcolati sui viaggi effettivamente conclusi.
* **Scanner Intelligente:** Sfrutta il framework Vision per estrarre i QR code direttamente dalle immagini della galleria e monitorare i giorni rimanenti alla scadenza.
* **Widget "Liquid Glass":** Widget per la Home Screen con design in vetro smerigliato per mostrare lo stato dell'abbonamento, i biglietti imminenti o il prossimo viaggio a colpo d'occhio.
* **Introduzione:** Al primo avvio, pagine animate mostrano ricerca, assistente, Live Activity, avvisi, biglietti dalle email, profilo e persone invitate dai Contatti.
* **Live Activity:** Il viaggio in corso, su sfondo smerigliato leggibile con ogni wallpaper, sulla Schermata di Blocco e nella Dynamic Island, con conto alla rovescia, binario, ritardi e posto; un solo viaggio attivo alla volta.
* **iPhone Duo:** Layout dedicato al pieghevole: barra laterale accanto al bordo da chiuso, a sinistra l’elenco o il viaggio, a destra la mappa da aperto.
* **Monitoraggio Live:** Tracking in tempo reale di orari, ritardi, binari e cancellazioni con calcolo dinamico dei tempi effettivi.
* **Gestione Gruppi ("I tuoi Posti"):** Organizzazione e visualizzazione delle carrozze e dei posti a sedere per tutti i compagni di viaggio.
* **Segui il viaggio:** Invita una persona con la sua email o il suo numero iCloud: apre il link che le mandi e vede il treno nella sua lista "Oggi", fino a fine giornata.
* **Integrazione con Calendario:** Sincronizzazione automatica dei viaggi con il calendario iOS per visualizzare gli impegni di viaggio insieme agli altri eventi personali.

## 🛠 Tech Stack & Architettura

Il progetto adotta un approccio pragmatico che combina le più recenti API Apple con una solida gestione asincrona dei dati.

* **Linguaggio:** Swift 6.2
* **UI Framework:** SwiftUI
* **Persistenza Dati:** **Core Data** con sincronizzazione iCloud per il database locale (Treni, Stop, Sedili, Favoriti e Pass).
* **Architettura:** MVVM (Model-View-ViewModel).
* **Concurrency:** Adozione di **Async/Await** per l'integrazione asincrona e **Grand Central Dispatch (DispatchGroup)** per la sincronizzazione di provider multipli (Italo/Trenitalia).
* **ActivityKit:** Live Activity per il viaggio in corso, avviata e aggiornata automaticamente.
* **Vision Framework:** Utilizzato per la scansione automatica e l'estrazione di dati dai QR code dei biglietti digitali.

### Sfide Tecniche Risolte

* **Normalizzazione Multi-Provider:** Layer di astrazione che unifica le risposte JSON eterogenee di provider differenti in un unico modello dati coerente.
* **Widget Integration:** Implementazione di widget trasparenti tramite `WidgetKit` per visualizzare informazioni critiche in tempo reale.
* **Algoritmi Custom:** Sviluppo di logiche per la normalizzazione dei binari e il calcolo delle distanze geospaziali tra le stazioni.

## 🗂 Struttura

| Cartella | Contenuto |
| --- | --- |
| `Vagoo/App` | Avvio dell'app, collegamenti, icona, recensioni |
| `Vagoo/Data` | Core Data con iCloud, ricerche recenti |
| `Vagoo/Railways` | Trenitalia, Italo, tabelloni, stazioni, acquisto dei biglietti |
| `Vagoo/Trains` | Percorso, posizione e avanzamento dei treni, viaggi salvati |
| `Vagoo/Email` | Lettura delle caselle e dei biglietti che contengono |
| `Vagoo/Tickets` | Codici, PDF e immagini di biglietti e abbonamenti |
| `Vagoo/Assistant` | Assistente con Apple Intelligence |
| `Vagoo/Sharing` | Inviti a seguire un treno |
| `Vagoo/LiveActivity` | Avvio e aggiornamento delle Live Activity |
| `Vagoo/Device` | Calendario, contatti, notifiche, permessi |
| `Vagoo/Views` | Una cartella per ogni parte dell'app, più i `Components` comuni |
| `Vagoo/Preview` | Dati inventati per anteprime e screenshot |
| `Shared/` | Modelli e testi in comune tra app e widget |
| `Widget/` | Widget e Live Activity |
| `Tests/` | Test |
| `Config/` | Info.plist ed entitlement |
| `Docs/` | Note per l'App Store e informativa sulla privacy |
| `Images/` | `Banners` e `Screenshots` per l'App Store, `Socials` con una cartella per post, chiamata con il giorno |
| `scripts/` | Creano le immagini in `Images` e la rete ferroviaria |

L'app si chiamava Rail: i suoi identificativi (`com.francescoparadis.Rail`, `iCloud.Rail`, `group.com.francescoparadis.Rail`) restano quelli, altrimenti i dati già salvati andrebbero persi.

## 🚉 Correggere una stazione

Le stazioni sono in `Vagoo/Resources/stations.csv` (coordinate e nomi) e `italo_stations.csv` (codici Italo). Basta correggere la riga e fare push su `main`: a ogni avvio l'app scarica i due file da GitHub e li usa dall'avvio successivo, senza una nuova versione. Non vanno spostati né rinominati, e le colonne non cambiano: le app installate li leggono da lì.

## 🛤️ Rete ferroviaria

I percorsi sulla mappa si calcolano sul telefono, subito e senza rete, da `Vagoo/Resources/rails.bin`: i binari italiani di [OpenStreetMap](https://www.openstreetmap.org/copyright) (© i collaboratori di OpenStreetMap, licenza ODbL). Un treno inverte la marcia solo dove ferma o dove non c'è altra via. `python3 scripts/rails.py` scarica i binari aggiornati e riscrive il file.

## 📸 Immagini per l'App Store

`scripts/screenshots.sh` crea gli screenshot, in italiano e su dati inventati (nessun account necessario), con cornice e titolo, in `Images/Screenshots/`: `pro` per iPhone 18 Pro (1206 × 2622), `open` per iPhone Duo aperto (2853 × 2007), entrambi se non indichi nulla. I titoli e i nomi dei simulatori sono in cima allo script (le parole tra `*asterischi*` vanno in New York corsivo). Le cornici ufficiali Apple (Apple Design Resources) vengono scaricate la prima volta in `~/Library/Caches/vagoo-bezels`, fuori dal repository.

`swift scripts/banners.swift` crea le immagini di intestazione (3840 × 1646), dei risultati di ricerca (3840 × 2560) e della pagina LinkedIn (3840 × 650) in `Images/Banners/`: un viaggio che attraversa una mappa ferroviaria, con fermate, binari e il treno in corsa; `safe` disegna anche l’area sicura di Apple. Con `social 2026-12-29` crea la stessa immagine con icona e nome per un post LinkedIn e una storia Instagram, in `Images/Socials/<giorno>`.

## 📄 Licenza

Questo progetto è distribuito sotto licenza **GNU GPLv3**. Sei libero di studiare, modificare e utilizzare il codice, ma qualsiasi lavoro derivato deve rimanere open source sotto la stessa licenza. Vedi il file `LICENSE` per maggiori dettagli.

## 📬 Contatti

🌐 **Website:** [francescoparadiso.com](https://www.francescoparadiso.com)

🔗 **LinkedIn:** [Francesco Pio Paradiso](https://www.linkedin.com/in/francescopioparadiso)

## 🚀 Download

Scarica Vagoo direttamente dall'App Store e inizia a viaggiare meglio.

[<img src="https://upload.wikimedia.org/wikipedia/commons/3/3c/Download_on_the_App_Store_Badge.svg" width="200">](https://apps.apple.com/app/id6755895103)
