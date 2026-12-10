# K1 nozzle board: Klipper updates through Katapult (no ST-Link)

**English** · [Italiano](README.it.md)

`flash-nozzle.sh` builds Klipper for the Creality K1 nozzle board and flashes it over the
serial line through the [Katapult](https://github.com/Arksine/katapult) bootloader. You no
longer need an ST-Link for every Klipper update: only once, to install Katapult.

It was written for a **K1-NOZZLE-M V1.2** board whose original GD32F303 was replaced with an
**STM32F103C8T6**, running mainline Klipper on a separate host (Raspberry Pi / CM5 etc.).
It works with any serial Klipper MCU that has Katapult, given the right build config.

## What the script does

1. Refuses to run while the printer is printing or paused.
2. Reads the serial device and baud rate of `[mcu nozzle_mcu]` from your `printer.cfg`
   (through Moonraker).
3. Builds Klipper from `configs/klipper-k1-nozzle-stm32f103.config` in a separate output
   folder (`~/klipper/out-nozzle`): your host build (`~/klipper/.config`) is not touched.
4. Stops Klipper, asks the MCU to reboot into Katapult and flashes it, retrying up to 3 times.
5. Starts Klipper again (sending `FIRMWARE_RESTART` if another MCU is left in shutdown)
   and prints the old and new firmware version.

## Hardware

| | |
|---|---|
| Board | Creality K1-NOZZLE-M V1.2 |
| MCU | STM32F103C8T6 (replaces the GD32F303) |
| Crystal | 8 MHz |
| Link to the host | Serial on USART2 PA2/PA3 (e.g. a CH340 USB adapter) |
| Bootloader | Katapult, 8 KiB, 250000 baud |
| Klipper | 8 KiB offset, 250000 baud |

## One-time setup: install Katapult

You need the ST-Link this one last time.

```bash
cd ~ && git clone https://github.com/Arksine/katapult
cd ~/katapult
cp ~/k1-nozzle-katapult-flash/configs/katapult-k1-nozzle-stm32f103.config .config
make olddefconfig && make
```

Flash `out/katapult.bin` at **0x08000000** with your ST-Link, for example:

```bash
st-flash write out/katapult.bin 0x08000000
```

Katapult `make menuconfig` settings, if you prefer to set them by hand:

- Micro-controller Architecture: STMicroelectronics STM32
- Processor model: STM32F103
- Build Katapult deployment application: Do not build
- Clock Reference: 8 MHz crystal
- Communication interface: Serial (on USART2 PA3/PA2)
- Application start offset: 8KiB offset
- Baud rate for serial port: 250000
- Support bootloader entry on rapid double click of reset button: enabled

With no application installed, Katapult stays in the bootloader, so the script can do the
first Klipper flash too.

## Install the script

```bash
cd ~ && git clone https://github.com/MzTechnology97/k1-nozzle-katapult-flash
chmod +x ~/k1-nozzle-katapult-flash/flash-nozzle.sh
```

Klipper `make menuconfig` settings used by `configs/klipper-k1-nozzle-stm32f103.config`:

- Enable extra low-level configuration options: enabled
- Micro-controller Architecture: STMicroelectronics STM32
- Processor model: STM32F103
- Bootloader offset: 8KiB bootloader
- Clock Reference: 8 MHz crystal
- Communication interface: Serial (on USART2 PA3/PA2)
- Baud rate for serial port: 250000
- GPIO pins to set at micro-controller startup: `!PB5,!PB6,!PB7` (fans and heater off at boot)

The baud rate must match `baud:` in `[mcu nozzle_mcu]` of your `printer.cfg`. 250000 is the
rate Klipper recommends: on the STM32F103 it divides exactly (36 MHz / 250000 = 144) and it
leaves more room for the ADXL345 on the nozzle board during resonance tests.

### Changing the Klipper baud rate (e.g. from 230400 to 250000)

The firmware running now still listens at the old rate, so:

1. Set `CONFIG_SERIAL_BAUD` in `configs/klipper-k1-nozzle-stm32f103.config`.
2. Flash, passing the **old** rate: `./flash-nozzle.sh -k 230400`.
3. Set the new `baud:` in `[mcu nozzle_mcu]` and restart Klipper.

## Usage

After every Klipper update, with the printer idle:

```bash
~/k1-nozzle-katapult-flash/flash-nozzle.sh
```

Example output:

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

### Options

| Option | Meaning | Default |
|---|---|---|
| `-m NAME` | Klipper MCU name in `printer.cfg` | `nozzle_mcu` |
| `-c FILE` | Klipper build config | `configs/klipper-k1-nozzle-stm32f103.config` |
| `-b BAUD` | Katapult baud rate | `250000` |
| `-d DEV` | Serial device | `serial:` of `[mcu NAME]` |
| `-k BAUD` | Klipper baud rate | `baud:` of `[mcu NAME]` |
| `-n` | Do not build, flash the existing `out-nozzle/klipper.bin` | |
| `-y` | Do not ask for confirmation | |

Environment variables: `KLIPPER_DIR` (`~/klipper`), `KATAPULT_DIR` (`~/katapult`),
`MOONRAKER` (`http://localhost:7125`).

## Things learned the hard way

- **Do not run `flashtool.py -s` (status) before flashing.** It ends the session with
  `COMPLETE`, so the MCU leaves Katapult and boots Klipper again. The next flash then fails
  with `Error sending command [CONNECT] to Device`. The script requests the bootloader and
  flashes right away.
- **The bootloader request is a single raw packet** sent at the Klipper baud rate. Klipper
  sometimes drops it, so the script retries.
- **Two baud rates**: the request goes at the Klipper rate, the flash at the Katapult rate.
  They can differ: the script takes them from `-k` and `-b`.

## Troubleshooting

- **`flash failed` and the nozzle MCU does not answer any more**: power the printer off and
  on. Katapult is never overwritten, so it can always be reached again.
- **Klipper still runs the old firmware**: the request did not reach the MCU. Check the
  serial device and the baud rates (`-d`, `-k`, `-b`).
- **The application is broken and Katapult is not reachable**: double-click reset (short
  NRST to GND twice quickly on the SWD header) to enter Katapult, or use the ST-Link.

## Disclaimer

Use at your own risk. Replacing the MCU and flashing firmware can damage your hardware.
This project is not affiliated with Creality, Klipper or Katapult.

## License

MIT
