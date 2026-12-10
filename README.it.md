# Scheda testina K1: aggiornare Klipper con Katapult (senza ST-Link)

[English](README.md) · **Italiano**

`flash-nozzle.sh` compila Klipper per la scheda della testina della Creality K1 e la
flasha dalla seriale tramite il bootloader [Katapult](https://github.com/Arksine/katapult).
Non serve più l'ST-Link a ogni aggiornamento di Klipper: solo una volta, per installare
Katapult.

È stato scritto per una scheda **K1-NOZZLE-M V1.2** in cui il GD32F303 originale è stato
sostituito con un **STM32F103C8T6**, con Klipper ufficiale su un host separato (Raspberry Pi,
CM5 ecc.). Funziona con qualsiasi MCU Klipper su seriale che abbia Katapult, con la giusta
configurazione di compilazione.

## Cosa fa lo script

1. Si rifiuta di partire se la stampante sta stampando o è in pausa.
2. Legge la porta seriale e il baud rate di `[mcu nozzle_mcu]` dal tuo `printer.cfg`
   (tramite Moonraker).
3. Compila Klipper da `configs/klipper-k1-nozzle-stm32f103.config` in una cartella separata
   (`~/klipper/out-nozzle`): la configurazione dell'host (`~/klipper/.config`) non viene toccata.
4. Ferma Klipper, fa riavviare la MCU in Katapult e la flasha, ritentando fino a 3 volte.
5. Riavvia Klipper (con `FIRMWARE_RESTART` se un'altra MCU è rimasta in shutdown) e mostra
   la versione del firmware vecchia e nuova.

## Hardware

| | |
|---|---|
| Scheda | Creality K1-NOZZLE-M V1.2 |
| MCU | STM32F103C8T6 (al posto del GD32F303) |
| Quarzo | 8 MHz |
| Collegamento all'host | Seriale su USART2 PA2/PA3 (per esempio un adattatore USB CH340) |
| Bootloader | Katapult, 8 KiB, 250000 baud |
| Klipper | offset 8 KiB, 250000 baud |

## Una volta sola: installare Katapult

Per quest'ultima volta serve l'ST-Link.

```bash
cd ~ && git clone https://github.com/Arksine/katapult
cd ~/katapult
cp ~/k1-nozzle-katapult-flash/configs/katapult-k1-nozzle-stm32f103.config .config
make olddefconfig && make
```

Scrivi `out/katapult.bin` all'indirizzo **0x08000000** con l'ST-Link, per esempio:

```bash
st-flash write out/katapult.bin 0x08000000
```

Le impostazioni di Katapult in `make menuconfig`, se preferisci inserirle a mano:

- Micro-controller Architecture: STMicroelectronics STM32
- Processor model: STM32F103
- Build Katapult deployment application: Do not build
- Clock Reference: 8 MHz crystal
- Communication interface: Serial (on USART2 PA3/PA2)
- Application start offset: 8KiB offset
- Baud rate for serial port: 250000
- Support bootloader entry on rapid double click of reset button: attivo

Se non c'è ancora un firmware installato, Katapult resta nel bootloader: lo script può fare
anche il primo flash di Klipper.

## Installare lo script

```bash
cd ~ && git clone https://github.com/MzTechnology97/k1-nozzle-katapult-flash
chmod +x ~/k1-nozzle-katapult-flash/flash-nozzle.sh
```

Le impostazioni di Klipper in `make menuconfig` usate da
`configs/klipper-k1-nozzle-stm32f103.config`:

- Enable extra low-level configuration options: attivo
- Micro-controller Architecture: STMicroelectronics STM32
- Processor model: STM32F103
- Bootloader offset: 8KiB bootloader
- Clock Reference: 8 MHz crystal
- Communication interface: Serial (on USART2 PA3/PA2)
- Baud rate for serial port: 250000
- GPIO pins to set at micro-controller startup: `!PB5,!PB6,!PB7` (ventole e riscaldatore
  spenti all'avvio)

Il baud rate deve essere uguale a `baud:` in `[mcu nozzle_mcu]` del tuo `printer.cfg`.
250000 è il valore consigliato da Klipper: sullo STM32F103 si divide esattamente
(36 MHz / 250000 = 144) e lascia più margine all'ADXL345 della testina durante la misura delle
risonanze.

### Cambiare il baud rate di Klipper (per esempio da 230400 a 250000)

Il firmware che gira adesso ascolta ancora alla velocità vecchia, quindi:

1. Imposta `CONFIG_SERIAL_BAUD` in `configs/klipper-k1-nozzle-stm32f103.config`.
2. Flasha passando la velocità **vecchia**: `./flash-nozzle.sh -k 230400`.
3. Metti il nuovo `baud:` in `[mcu nozzle_mcu]` e riavvia Klipper.

## Uso

Dopo ogni aggiornamento di Klipper, con la stampante ferma:

```bash
~/k1-nozzle-katapult-flash/flash-nozzle.sh
```

Esempio di output:

```
MCU:      nozzle_mcu  (/dev/ttyUSB0, Klipper 250000 baud, Katapult 250000 baud)
Firmware: v0.13.0-425-g867d73f0
Building Klipper with klipper-k1-nozzle-stm32f103.config...
New:      v0.14.0-11-g716ec7c2d
Flash nozzle_mcu now? Klipper will be stopped. [y/N] y
Requesting Katapult (attempt 1/3)...
Katapult Connected
Write complete: 41 pages
Verification Complete: SHA = ...
Programming Complete
Waiting for Klipper...
Klipper:  ready
Firmware: v0.14.0-11-g716ec7c2d  (was v0.13.0-425-g867d73f0)
```

Alla domanda di conferma puoi rispondere `y` oppure `s`.

### Opzioni

| Opzione | Significato | Predefinito |
|---|---|---|
| `-m NOME` | Nome della MCU in `printer.cfg` | `nozzle_mcu` |
| `-c FILE` | Configurazione di compilazione di Klipper | `configs/klipper-k1-nozzle-stm32f103.config` |
| `-b BAUD` | Baud rate di Katapult | `250000` |
| `-d DEV` | Porta seriale | `serial:` di `[mcu NOME]` |
| `-k BAUD` | Baud rate di Klipper | `baud:` di `[mcu NOME]` |
| `-n` | Non compila, flasha `out-nozzle/klipper.bin` già presente | |
| `-y` | Non chiede conferma | |

Variabili d'ambiente: `KLIPPER_DIR` (`~/klipper`), `KATAPULT_DIR` (`~/katapult`),
`MOONRAKER` (`http://localhost:7125`).

## Cose scoperte a mie spese

- **Non lanciare `flashtool.py -s` (stato) prima del flash.** Chiude la sessione con
  `COMPLETE`, quindi la MCU esce da Katapult e riavvia Klipper. Il flash successivo fallisce
  con `Error sending command [CONNECT] to Device`. Lo script richiede il bootloader e flasha
  subito dopo.
- **La richiesta del bootloader è un solo pacchetto** inviato al baud rate di Klipper.
  A volte Klipper lo perde, per questo lo script ritenta.
- **Due baud rate**: la richiesta va al baud rate di Klipper, il flash a quello di Katapult.
  Possono essere diversi: lo script li prende da `-k` e `-b`.

## Problemi

- **`flash failed` e la testina non risponde più**: spegni e riaccendi la stampante.
  Katapult non viene mai sovrascritto, quindi resta sempre raggiungibile.
- **Klipper ha ancora il firmware vecchio**: la richiesta non è arrivata alla MCU. Controlla
  la porta seriale e i baud rate (`-d`, `-k`, `-b`).
- **Il firmware è rovinato e Katapult non risponde**: fai un doppio reset rapido (collega
  NRST a GND due volte di seguito sull'header SWD) per entrare in Katapult, oppure usa
  l'ST-Link.

## Avvertenze

Lo usi a tuo rischio. Sostituire la MCU e flashare il firmware può danneggiare l'hardware.
Questo progetto non è legato a Creality, Klipper o Katapult.

## Licenza

MIT
